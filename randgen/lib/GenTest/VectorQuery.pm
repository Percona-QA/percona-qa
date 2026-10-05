# Copyright (c) 2026 Percona LLC. Use is subject to license terms.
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
#     ORDER BY DISTANCE(col, <const expr>[, 'METRIC']) LIMIT n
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
	return undef unless $tail =~ /^\s*(?:ASC\s+)?LIMIT\s+(\d+)\s*$/i;
	my $limit = $1;
	return undef if $limit < 1;

	my @args = split_args($inner);
	return undef unless @args >= 2;
	my $metric = (@args >= 3 && $args[2] =~ /^'([^']*)'$/) ? uc($1) : 'EUCLIDEAN';

	return {
		select => $sel, schema => $schema, table => $table, hints => \@hints,
		where => $where, order_expr => $fn_name . '(' . $inner . ')',
		column => unquote($args[0]), metric => $metric, limit => $limit,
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
sub helper_dbh {
	my $dsn = shift;
	my $dbh = $helpers{$dsn};
	return $dbh if defined $dbh && $dbh->ping;
	$dbh = DBI->connect($dsn, undef, undef, { PrintError => 0, RaiseError => 0, mysql_auto_reconnect => 0 });
	$helpers{$dsn} = $dbh;
	return $dbh;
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

# Single-column primary key name, or undef.
sub primary_key {
	my ($dbh, $schema, $table) = @_;
	my $rows = $dbh->selectall_arrayref(
		"SELECT COLUMN_NAME FROM information_schema.statistics " .
		"WHERE table_schema = IFNULL(?, DATABASE()) AND table_name = ? AND index_name = 'PRIMARY' ORDER BY seq_in_index",
		undef, $schema, $table);
	return (defined $rows && @$rows == 1) ? $rows->[0][0] : undef;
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
#   VECTOR_XPASS_FAIL=1         an unexpected pass FAILS the run (CI: stale
#                               markers must be removed)
# ---------------------------------------------------------------------------
my (%xfail, %xpass);

# $correct: did the server behave correctly for this query?
# Returns 1 if the run may continue (not a failure), 0 if it must fail.
sub known_bug_outcome {
	my ($bug, $correct, $context) = @_;
	if (!$correct) {
		my $n = ++$xfail{$bug};
		say("VectorKnownBug: XFAIL $bug (expected failure #$n): $context")
			if $n == 1 || $n % 100 == 0;
		return $ENV{VECTOR_KNOWN_BUGS_STRICT} ? 0 : 1;
	}
	my $n = ++$xpass{$bug};
	say("VectorKnownBug: XPASS $bug -- the query behaved CORRECTLY; the bug appears fixed, remove its marker: $context")
		if $n == 1 || $n % 100 == 0;
	return $ENV{VECTOR_XPASS_FAIL} ? 0 : 1;
}

# Per-process counters. RQG worker processes do not run END blocks, so these are
# reported by the periodic log lines in known_bug_outcome (1st occurrence, then
# every 100th, each carrying the running count) rather than in a final summary.
sub known_bug_counts {
	return ({ %xfail }, { %xpass });
}

1;
