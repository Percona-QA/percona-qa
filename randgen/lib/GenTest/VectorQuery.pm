# Copyright (c) 2026 Percona LLC
#
# This program is free software; you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation; version 2 of the License.
#
# This program is distributed in the hope that it will be useful, but
# WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the GNU
# General Public License for more details.

# Shared helpers for the vector-index validators (VectorHintHonoured,
# VectorAnnEquivalence): recognising an ANN query, reading its index hints,
# deciding what the hints imply for the vector index, and a private helper
# connection so a validator never touches the worker's own session state.

package GenTest::VectorQuery;

use strict;
use DBI;
use GenTest;

# Query text without comments, whitespace collapsed, trailing ';' dropped.
sub normalize {
	my $q = shift;
	$q =~ s{/\*.*?\*/}{ }gs;
	$q =~ s/\s+/ /g;
	$q =~ s/^\s+|\s+$//g;
	$q =~ s/\s*;\s*$//;
	return $q;
}

# Text of the balanced (...) group that starts at $pos (which must point at
# '('); returns (inner text, position after the closing ')'), or () if unbalanced.
sub balanced {
	my ($s, $pos) = @_;
	return () unless substr($s, $pos, 1) eq '(';
	my ($depth, $in_str) = (0, '');
	for (my $i = $pos; $i < length($s); $i++) {
		my $c = substr($s, $i, 1);
		if ($in_str ne '') {
			$in_str = '' if $c eq $in_str;
			next;
		}
		if ($c eq "'" || $c eq '"' || $c eq '`') { $in_str = $c; next; }
		$depth++ if $c eq '(';
		if ($c eq ')') {
			$depth--;
			return (substr($s, $pos + 1, $i - $pos - 1), $i + 1) if $depth == 0;
		}
	}
	return ();
}

# Split on top-level commas (outside quotes and nested parentheses).
sub split_args {
	my $s = shift;
	my (@out, $cur, $depth, $in_str);
	($cur, $depth, $in_str) = ('', 0, '');
	foreach my $c (split //, $s) {
		if ($in_str ne '') {
			$cur .= $c;
			$in_str = '' if $c eq $in_str;
			next;
		}
		if ($c eq "'" || $c eq '"' || $c eq '`') { $in_str = $c; $cur .= $c; next; }
		$depth++ if $c eq '(';
		$depth-- if $c eq ')';
		if ($c eq ',' && $depth == 0) { push @out, $cur; $cur = ''; next; }
		$cur .= $c;
	}
	push @out, $cur if $cur =~ /\S/;
	s/^\s+|\s+$//g foreach @out;
	return @out;
}

sub unquote {
	my $n = shift;
	$n =~ s/^\s*`?//; $n =~ s/`?\s*$//;
	return $n;
}

# Parses a single-table "ANN query":
#   SELECT <cols> FROM [schema.]table [hints] [WHERE ...]
#     ORDER BY DISTANCE(col, <const expr>[, 'METRIC']) LIMIT n [OFFSET m | LIMIT m, n]
# Returns a hashref, or undef for anything else (joins, aliases, GROUP BY,
# DESC, UNION, subqueries...). Hint clauses are returned as
#   { kind => IGNORE|USE|FORCE, scope => ALL|JOIN|ORDER BY|GROUP BY, names => [..] }
sub parse_ann {
	my $sql = shift;
	my $q = normalize($sql);
	return undef unless $q =~ m{^SELECT\s+(.+?)\s+FROM\s+(?:`?(\w+)`?\.)?`?(\w+)`?(.*)$}is;
	my ($sel, $schema, $table, $rest) = ($1, $2, $3, $4);
	return undef if $sel =~ /\bSELECT\b/i || $sel =~ /^\s*(DISTINCT|SQL_\w+)\b/i;

	my @hints;
	$rest =~ s/^\s+//;
	while ($rest =~ s{^(IGNORE|USE|FORCE)\s+(?:INDEX|KEY)(?:\s+FOR\s+(JOIN|ORDER\s+BY|GROUP\s+BY))?\s*\(([^)]*)\)\s*}{}i) {
		my ($kind, $scope, $names) = (uc($1), $2, $3);
		$scope = defined $scope ? uc($scope) : 'ALL';
		$scope =~ s/\s+/ /g;
		my @names = map { unquote($_) } grep { /\S/ } split(/,/, $names);
		push @hints, { kind => $kind, scope => $scope, names => \@names };
	}

	my $where = '';
	if ($rest =~ s/^WHERE\s+(.+?)\s+(?=ORDER\s+BY\b)//is) {
		$where = $1;
		return undef if $where =~ /\b(SELECT|JOIN|UNION|GROUP\s+BY|ORDER\s+BY|LIMIT)\b/i;
	}
	return undef unless $rest =~ s/^ORDER\s+BY\s+//i;

	return undef unless $rest =~ /^(VECTOR_DISTANCE|DISTANCE)\s*\(/i;
	my $fn_name = uc($1);
	my $paren_at = index($rest, '(');
	my ($inner, $after) = balanced($rest, $paren_at);
	return undef unless defined $inner;
	my $tail = substr($rest, $after);
	my ($limit, $offset);
	if    ($tail =~ /^\s*(?:ASC\s+)?LIMIT\s+(\d+)\s+OFFSET\s+(\d+)\s*$/i) { ($limit, $offset) = ($1, $2); }
	elsif ($tail =~ /^\s*(?:ASC\s+)?LIMIT\s+(\d+)\s*,\s*(\d+)\s*$/i)      { ($offset, $limit) = ($1, $2); }
	elsif ($tail =~ /^\s*(?:ASC\s+)?LIMIT\s+(\d+)\s*$/i)                    { ($limit, $offset) = ($1, 0); }
	else { return undef; }
	return undef if $limit < 1;

	my @args = split_args($inner);
	return undef unless @args >= 2;
	my $metric = (@args >= 3 && $args[2] =~ /^'([^']*)'$/) ? uc($1) : 'EUCLIDEAN';

	return {
		select => $sel, schema => $schema, table => $table, hints => \@hints,
		where => $where, order_expr => $fn_name . '(' . $inner . ')',
		column => unquote($args[0]), metric => $metric, limit => $limit, offset => $offset,
		qualified_table => (defined $schema ? "`$schema`.`$table`" : "`$table`"),
		sql => $q,
	};
}

# What the query's hints imply for the vector index $vk ("is it still allowed
# to answer this ORDER BY DISTANCE() LIMIT n?"). The ANN search is an ORDER BY
# optimisation that is also an access path, so it is available only if the
# hints leave the index available in BOTH the JOIN and ORDER BY scopes.
# Semantics (same as for an ordinary index, see
# conf/vector_index_hnsw/README.md): within one scope, USE/FORCE hints restrict
# the usable indexes to the union of their lists, IGNORE hints remove indexes,
# a hint without FOR applies to every scope, GROUP BY scope is irrelevant here.
#
# Returns (expected, detail): expected is 1 (vector search expected), 0 (must
# not be used) or undef (not asserted: FORCE INDEX ... FOR ORDER BY has no
# agreed plan). detail = { join => 0|1, order_by => 0|1 }.
sub expected_vector_use {
	my ($hints, $vk) = @_;
	my %avail;
	foreach my $scope ('JOIN', 'ORDER BY') {
		my ($any_use, %use, %ignore) = (0);
		foreach my $h (@$hints) {
			next unless $h->{scope} eq 'ALL' || $h->{scope} eq $scope;
			if ($h->{kind} eq 'IGNORE') {
				$ignore{$_} = 1 foreach @{$h->{names}};
			} else {
				$any_use = 1;
				$use{$_} = 1 foreach @{$h->{names}};
			}
		}
		$avail{$scope} = ((!$any_use || $use{$vk}) && !$ignore{$vk}) ? 1 : 0;
	}
	my $detail = { join => $avail{'JOIN'}, order_by => $avail{'ORDER BY'} };
	foreach my $h (@$hints) {
		return (undef, $detail) if $h->{kind} eq 'FORCE' && $h->{scope} eq 'ORDER BY';
	}
	return (($avail{'JOIN'} && $avail{'ORDER BY'}) ? 1 : 0, $detail);
}

# A per-process cache of helper connections, so a validator never runs its
# own statements (transactions, EXPLAIN) on the worker's connection.
my %helpers;
# $tag gives a caller that changes session variables a connection of its own.
sub helper_dbh {
	my ($dsn, $tag) = @_;
	my $key = $dsn . '|' . ($tag // '');
	my $dbh = $helpers{$key};
	return $dbh if defined $dbh && $dbh->ping;
	$dbh = DBI->connect($dsn, undef, undef, { PrintError => 0, RaiseError => 0, mysql_auto_reconnect => 0 });
	$helpers{$key} = $dbh;
	return $dbh;
}

# Run a validator's own probe (EXPLAIN, a snapshot read) and return its rows, or undef when the probe did not really run.  A probe that dies with its
# connection can hand back [] instead of undef (the error comes while rows are fetched), and [] is true in Perl, so `unless ($rows)` does not catch
# it; the validator then reads "no rows" as a verdict (the end-of-run kill by CrashRecovery turned that into a false STATUS_ENVIRONMENT_FAILURE in
# VectorAnnExplain, 2026-11-02: 5 of 16 clean-build trials).  $allow_empty is for a probe whose empty answer is legitimate (an ANN SELECT on an
# empty table); EXPLAIN never is empty.
sub probe_rows {
	my ($dbh, $sql, $allow_empty) = @_;
	my $rows = eval { $dbh->selectall_arrayref($sql) };
	return undef if $@ || !$rows || $dbh->err;
	return undef if !$allow_empty && !@$rows;
	return $rows;
}

# Does the server answer $sql through a vector index?  1 / 0, or undef when the EXPLAIN did not run (no evidence either
# way).  Anything that judges graph quality must ask first: a table scan finds every row, so it passes vacuously.
sub uses_vector_index {
	my ($dbh, $sql) = @_;
	my $rows = probe_rows($dbh, "EXPLAIN FORMAT=TREE $sql");
	return undef unless $rows;
	return (join("\n", map { $_->[0] // '' } @$rows) =~ /Vector index search/i) ? 1 : 0;
}

# From the text of SHOW CREATE TABLE: (key name, column, the whole key clause) of the first VECTOR key, or ().
# The server prints one key per line, e.g.  VECTOR KEY `vk` (`v`) USING `hnsw` (`M`=16, `metric`=`cosine`) COMMENT 'x'
# and the clause, options included, can be used again in ALTER TABLE ... ADD.
sub vector_key {
	my ($create) = @_;
	return () unless defined $create && $create =~ /^\s*(VECTOR\s+KEY\s+`?(\w+)`?\s*\(\s*`?(\w+)`?\s*\).*?),?\s*$/mi;
	return ($2, $3, $1);
}

# The metric of the vector index in a SHOW CREATE TABLE text: 'EUCLIDEAN' (the default), 'COSINE', or undef for a metric
# the callers have no query for.
sub self_match {
	my ($distance, $limit) = @_;
	# Perl reads undef as 0, so without the defined test a NULL distance would count as a perfect match
	# abs: cosine can round to just below 0, but -1 is a wrong distance, not a match
	return defined $distance && abs($distance) < $limit;
}

sub parse_metric {
	my ($ddl) = @_;
	return undef unless defined $ddl;
	# SHOW CREATE TABLE quotes both sides: USING `hnsw` (`M`=8, `metric`=`cosine`)
	return 'EUCLIDEAN' unless $ddl =~ /`?metric`?\s*=\s*[`'"]?(\w+)/i;
	my $m = uc($1);
	return $m if $m eq 'COSINE' || $m eq 'EUCLIDEAN';
	return undef;
}

# Names of the vector indexes on [schema.]table whose column is $column.
sub vector_index_names {
	my ($dbh, $schema, $table, $column) = @_;
	my $rows = $dbh->selectall_arrayref(
		"SELECT INDEX_NAME, COLUMN_NAME FROM information_schema.statistics " .
		"WHERE table_schema = IFNULL(?, DATABASE()) AND table_name = ? AND index_type = 'VECTOR'",
		undef, $schema, $table);
	return () unless $rows;
	return map { $_->[0] } grep { lc($_->[1]) eq lc($column) } @$rows;
}

# Non-vector columns of [schema.]table as [{ name, virtual }]; virtual is 1 for
# a VIRTUAL GENERATED column (not stored in the clustered record, computed on read).
sub comparable_columns {
	my ($dbh, $schema, $table) = @_;
	my $rows = $dbh->selectall_arrayref(
		"SELECT COLUMN_NAME, DATA_TYPE, EXTRA FROM information_schema.columns " .
		"WHERE table_schema = IFNULL(?, DATABASE()) AND table_name = ? ORDER BY ordinal_position",
		undef, $schema, $table);
	return () unless $rows;
	return map { { name => $_->[0], virtual => (($_->[2] // '') =~ /VIRTUAL GENERATED/i ? 1 : 0) } }
		grep { lc($_->[1]) ne 'vector' } @$rows;
}

# Single-column primary key name, or undef.
sub primary_key {
	my ($dbh, $schema, $table) = @_;
	my $rows = $dbh->selectall_arrayref(
		"SELECT COLUMN_NAME FROM information_schema.statistics " .
		"WHERE table_schema = IFNULL(?, DATABASE()) AND table_name = ? AND index_name = 'PRIMARY' ORDER BY seq_in_index",
		undef, $schema, $table);
	return (defined $rows && @$rows == 1) ? $rows->[0][0] : undef;
}

# The exact twin of a parsed ANN query: the same statement with every vector
# index of the table ignored, so it is answered by a scan + sort.
sub twin_sql {
	my ($ann, $vk) = @_;
	my $where = $ann->{where} ne '' ? " WHERE $ann->{where}" : '';
	my $limit = "LIMIT $ann->{limit}" . ($ann->{offset} ? " OFFSET $ann->{offset}" : '');
	return "SELECT $ann->{select} FROM $ann->{qualified_table} IGNORE INDEX (`$vk`)$where ORDER BY $ann->{order_expr} $limit";
}

# Error numbers that may legitimately differ between an ANN query and its scan twin
# (timing, session or data dependent), so a difference proves nothing:
#   transient / environment: lock wait, deadlock, killed, connection lost, resource limits,
#                            statement timeouts
#   DDL-churn dependent:     table/column/index gone or just re-created
#   data dependent:          a DOUBLE overflow (1690) or out-of-range value raised by
#                            DISTANCE() for a row the scan visits but the ANN search never does
my %PARITY_SKIP = map { $_ => 1 } (
	1205, 1213, 1317, 2006, 2013, 2003, 1053, 1040, 1041, 1114, 1021, 3024, 1969, 3169, 3170,
	1146, 1054, 1051, 1176, 1091, 1060, 1061, 1072, 3037, 1049,
	1690, 1264, 1292, 1366,
);
sub parity_skip_codes { return \%PARITY_SKIP; }

# Pure classifier (unit-tested without a server).
#   $orig, $twin: error numbers (0/undef = success) of the ANN query and its scan twin.
# Returns one of: BOTH_OK, MATCH (same error), SKIP (a transient or data-dependent error on
# either side), MISMATCH (one succeeds where the other fails, or different errors).
sub classify_parity {
	my ($orig, $twin, $extra_skip) = @_;
	$orig ||= 0; $twin ||= 0;
	foreach my $c ($orig, $twin) {
		return 'SKIP' if $c && ($PARITY_SKIP{$c} || ($extra_skip && $extra_skip->{$c}));
	}
	return 'BOTH_OK' if !$orig && !$twin;
	return 'MATCH'   if $orig == $twin;
	return 'MISMATCH';
}

# ---------------------------------------------------------------------------
# Known-bug (XFAIL/XPASS) accounting.
#
# A check that asserts the CORRECT behaviour will fail on a bug that is already
# known and would then drown out everything else in every run. Marking the
# check with the bug id turns that into an "expected failure": it is logged
# and counted but does not fail the run, and the day the bug is fixed the same
# check reports an "unexpected pass" so the marker gets removed instead of
# rotting. Two switches keep the marker honest:
#   VECTOR_KNOWN_BUGS_STRICT=1  an expected failure FAILS the run (proves the
#                               check still detects the bug)
#   VECTOR_XPASS_FAIL=1         a STREAK of unexpected passes (VECTOR_XPASS_STREAK,
#                               default 25) FAILS the run (CI: stale markers must
#                               be removed)
# ---------------------------------------------------------------------------
my (%xfail, %xpass, %streak);

# $correct: did the server behave correctly for this query?
# Returns 1 if the run may continue (not a failure), 0 if it must fail.
#
# An expected failure is simply counted. An unexpected pass is NOT evidence that
# the bug is fixed on its own: a single correct result can be a coincidence (0 == 0
# for a zero row, a plan that did not reach the bug, a filter that selected the same
# rows by chance). "Appears fixed" is therefore only reported after a STREAK of
# VECTOR_XPASS_STREAK (default 25) consecutive correct results for the bug with no
# expected failure in between; the streak resets on every expected failure.
# VECTOR_XPASS_FAIL=1 fails the run only once that streak is reached.
sub known_bug_outcome {
	my ($bug, $correct, $context) = @_;
	if (!$correct) {
		my $n = ++$xfail{$bug};
		$streak{$bug} = 0;
		say("VectorKnownBug: XFAIL $bug (expected failure #$n): $context")
			if $n == 1 || $n % 100 == 0;
		return $ENV{VECTOR_KNOWN_BUGS_STRICT} ? 0 : 1;
	}
	$xpass{$bug}++;
	my $run = ++$streak{$bug};
	my $need = $ENV{VECTOR_XPASS_STREAK} || 25;
	return 1 if $run < $need;
	say("VectorKnownBug: XPASS $bug -- $run consecutive correct results with no expected failure in between; the bug appears fixed, remove its marker. Last: $context")
		if $run == $need || $run % 100 == 0;
	return $ENV{VECTOR_XPASS_FAIL} ? 0 : 1;
}

# Per-process counters. RQG worker processes do not run END blocks, so these are
# reported by the periodic log lines in known_bug_outcome (1st occurrence, then
# every 100th, each carrying the running count) rather than in a final summary.
sub known_bug_counts {
	return ({ %xfail }, { %xpass });
}

1;
