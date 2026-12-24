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
#
# You should have received a copy of the GNU General Public License
# along with this program; if not, write to the Free Software
# Foundation, Inc., 51 Franklin St, Fifth Floor, Boston, MA 02110-1301
# USA

# Checks the parameters an HNSW index is shown with (PS-11612: the index is created with every parameter resolved and stored in the
# data dictionary, defaults included).  CheckFieldValue cannot do this: it compares numbers, and the only non-debug surface that
# shows the stored parameters is the text of SHOW CREATE TABLE.
#
# Opt-in via a marker comment on a SHOW CREATE TABLE statement:
#     SHOW CREATE TABLE t /* ExpectVectorParams M=25 ef_construction=200 metric=euclidean */
# The definition printed for the table's VECTOR KEY, "USING `hnsw` (`M`=25, `ef_construction`=200, `metric`=`euclidean`)", must hold
# EXACTLY the listed parameters with the listed values.  Exact, not "at least": a parameter that is stored but not expected means the
# expectation in the grammar is out of date, and a parameter that is missing is the very bug this validator exists for (before
# PS-11612 only the options the user typed were shown).  Keys compare case-insensitively (the server prints M, ef_construction,
# metric), values as written after lower-casing.
#
# "/* KnownBug=<id> */" works as in the other vector validators (GenTest::VectorQuery::known_bug_outcome).
#
# The parsing and comparison are plain functions so t/vector_validators.t can test them without a server.

package GenTest::Validator::VectorIndexParams;

require Exporter;
@ISA = qw(GenTest::Validator GenTest);

use strict;

use GenTest;
use GenTest::Constants;
use GenTest::Result;
use GenTest::Validator;
use GenTest::VectorQuery;

# "/* ExpectVectorParams k=v k=v */" -> { k => v } (keys and values lower-cased), or undef when the query carries no marker.
sub parse_expectation {
	my ($query) = @_;
	return undef unless defined $query && $query =~ m{/\*\s*ExpectVectorParams\s+([^*]*?)\s*\*/}sio;
	my %want;
	foreach my $pair (split /\s+/, $1) {
		next unless $pair =~ m{^([\w]+)=(\S+)$};
		$want{lc $1} = lc $2;
	}
	return %want ? \%want : undef;
}

# The text of SHOW CREATE TABLE -> { k => v } for the vector key's "USING `hnsw` (...)" list, or undef when there is no vector key.
# An index shown with no list at all gives {} (that is what a pre-PS-11612 index created without options looks like).
sub parse_definition {
	my ($create_sql) = @_;
	return undef unless defined $create_sql && $create_sql =~ m{VECTOR\s+KEY\s+`[^`]+`\s*\([^)]*\)\s*USING\s+`hnsw`\s*(?:\(([^)]*)\))?}sio;
	my $list = $1;
	my %have;
	if (defined $list) {
		foreach my $item (split /,/, $list) {
			next unless $item =~ m{^\s*`?([\w]+)`?\s*=\s*`?([^`\s]+)`?\s*$};
			$have{lc $1} = lc $2;
		}
	}
	return \%have;
}

# Returns a list of human-readable mismatches; empty when the definition holds exactly the expected parameters.
sub compare_params {
	my ($want, $have) = @_;
	my @bad;
	foreach my $k (sort keys %$want) {
		if (!exists $have->{$k}) { push @bad, "$k is not shown (expected $k=$want->{$k})" }
		elsif ($have->{$k} ne $want->{$k}) { push @bad, "$k=$have->{$k} (expected $want->{$k})" }
	}
	foreach my $k (sort keys %$have) { push @bad, "unexpected parameter $k=$have->{$k}" unless exists $want->{$k} }
	return @bad;
}

# shutdown, lock wait, deadlock, query killed, and the three lost-connection errors
my %interrupted = map { $_ => 1 } (1053, 1205, 1213, 1317, 2006, 2013, 2055);

sub validate {
	my ($validator, $executors, $results) = @_;

	my $result = $results->[0];
	my $query = $result->query();

	my $want = parse_expectation($query);
	return STATUS_WONT_HANDLE unless $want;
	# No definition to inspect.  That is excused only when the statement was interrupted; anything else (1146 after a refused
	# CREATE, say) means the table that should show these parameters is not there, and no other check looks at this marker.
	if ($result->status() != STATUS_OK || !defined $result->data() || !@{$result->data()}) {
		my $err = $result->err();
		return STATUS_OK if defined $err && $interrupted{$err};
		say("VectorIndexParams: no table definition to check (error " . ($err // 'none') . "). Query: $query");
		return STATUS_ENVIRONMENT_FAILURE;
	}

	my $known_bug = ($query =~ m{/\*\s*KnownBug=([\w.-]+)\s*\*/}sio) ? $1 : undef;

	# SHOW CREATE TABLE returns (Table, Create Table).
	my $have = parse_definition($result->data()->[0]->[1]);
	my @bad = defined $have ? compare_params($want, $have) : ('no VECTOR KEY with USING `hnsw` in the table definition');

	if (defined $known_bug) {
		my $ok = GenTest::VectorQuery::known_bug_outcome($known_bug, !@bad,
			"vector index parameters differ from the expectation: " . join('; ', @bad) . ". Query: $query");
		return STATUS_OK if $ok;
		say("VectorIndexParams: known bug $known_bug strict switch set; " . join('; ', @bad) . ". Query: $query");
		return STATUS_ENVIRONMENT_FAILURE;
	}

	return STATUS_OK unless @bad;
	say("VectorIndexParams: the vector index is not shown with the expected parameters: " . join('; ', @bad) . ". Query: $query");
	say("Definition:\n" . $result->data()->[0]->[1]);
	return STATUS_ENVIRONMENT_FAILURE;
}

1;
