# Copyright (C) 2013 Monty Program Ab
# Copyright (c) 2026 Percona LLC
# Modified by Percona LLC, 2026: see the git history for the changes.
# 
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License
# as published by the Free Software Foundation; either version 2
# of the License, or (at your option) any later version.
# 
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
# 
# You should have received a copy of the GNU General Public License
# along with this program; if not, write to the Free Software
# Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA  02110-1301, USA.


# For a query which has a specific comment of the form
#   Validate <fieldnum starting with 1> <operator: < > = <= >=> <value> for row <rownum starting with 1 or 'all'>
# the validator checks that the given requirement is met,
# i.e. that the value in the field <fieldnum> on the row <rownum> (or on all rows)
# satisfies the given condition <operator> <value>

package GenTest::Validator::CheckFieldValue;

require Exporter;
@ISA = qw(GenTest::Validator GenTest);

use strict;

use GenTest;
use GenTest::Comparator;
use GenTest::Constants;
use GenTest::Result;
use GenTest::Validator;
use GenTest::VectorQuery;

# innodb_hnsw_max_memory is global: while another session holds it down, this session's loads are refused and its index reads
# error, so a check on what it just built can fail on a healthy server.  A rule that can be hit this way runs
# "DO 0 /* CheckStart */" before its first load and marks its checks /* ExcuseIfCapped */.  A failed check is then excused only
# if this session got ER_CAPACITY_EXCEEDED (3170) after the baseline.
my $refusal_count = 'SELECT IFNULL(SUM(SUM_ERROR_RAISED), 0) FROM performance_schema.events_errors_summary_by_thread_by_error'
	. ' WHERE THREAD_ID = PS_CURRENT_THREAD_ID() AND ERROR_NUMBER = 3170';
my ($cap_baseline, $excused);

# A check marked /* SkipAfterError */ reads what earlier statements of its rule left in variables (a SELECT ... INTO, a CALL).
# If one of them errored after "DO 0 /* CheckStart */", those values are an old run's, or the procedure's passing defaults:
# the check is then neither a pass nor a failure.
my ($step_error, $skipped);

sub refusals {
	my ($dbh) = @_;
	my ($n) = eval { $dbh->selectrow_array($refusal_count) };
	return $n;
}

sub validate {
	my ($validator, $executors, $results) = @_;

	my $executor = $executors->[0];
	my $result = $results->[0];
	my $query = $result->query();

	if ($query =~ m{/\*\s*CheckStart\s*\*/}io) {
		$cap_baseline = refusals($executor->dbh());
		$step_error = undef;
		return STATUS_OK;
	}
	$step_error //= $result->err() // "unknown" if $result->status() != STATUS_OK;

	return STATUS_OK if $query !~ m{validate\s+(\d+)\s*([<>=]+)\s*(\w+)\s+for\s+row\s+(\d+|all)}io;
	my ($pos, $sign, $value, $row) = ($1, $2, $3, lc($4));

	# A query that raised an error has no result set to inspect (this used to
	# die dereferencing undef). Whether the error itself is acceptable is the
	# executor's/other validators' business, not this one's.
	return STATUS_OK if $result->status() != STATUS_OK || !defined $result->data();

	if (defined $step_error && $query =~ m{/\*\s*SkipAfterError\s*\*/}io) {
		$skipped++;
		say("CheckFieldValue: check skipped, an earlier statement of its rule failed with error $step_error ($skipped so far). Query: "
			. substr($query, 0, 300)) if $skipped == 1 || $skipped % 100 == 0;
		return STATUS_OK;
	}

	# Optional "/* KnownBug=<id> */": the asserted condition is the CORRECT
	# behaviour and the server is known to violate it. A violation is then an
	# expected failure (logged, run continues) and a pass an unexpected pass
	# ("appears fixed"). See GenTest::VectorQuery::known_bug_outcome for the
	# VECTOR_KNOWN_BUGS_STRICT / VECTOR_XPASS_FAIL switches.
	# "/* KnownBug=<id> witness=<field> */": a pass only counts as an unexpected pass
	# when field <field> of the same row is > 0, i.e. the check really looked at
	# something. A vacuous pass (nothing selected, lock not taken, empty table)
	# proves nothing about the bug, so it is neither reported nor counted.
	my ($known_bug, $witness_field) = ($query =~ m{/\*\s*KnownBug=([\w.-]+)(?:\s+witness=(\d+))?\s*\*/}io) ? ($1, $2) : (undef, undef);

	my @rownums = ();
	# 'all' rows of an empty result is checked as row 1, which is then missing
	if ( $row eq 'all' && @{$result->data()} ) { 
		foreach ( 0..$#{$result->data()} ) 
		{ 
			push @rownums, $_;
		}
	}
	else {
		@rownums = ( $row eq 'all' ? 0 : $row - 1 );
	}

	foreach my $r ( @rownums ) 
	{
		my $values = $result->data()->[$r] || [];
		my $val = $values->[$pos-1];
		# Perl compares undef as 0, so a NULL or a missing row would satisfy "= 0" or "<= 6"
		if ( !defined $val
			or ( ( $sign eq '=' or $sign eq '==' ) and not ( $val == $value ) )
			or ( ( $sign eq '<' ) and not ( $val < $value ) ) 
			or ( ( $sign eq '>' ) and not ( $val > $value ) )
			or ( ( $sign eq '<=' ) and not ( $val <= $value ) )
			or ( ( $sign eq '>=' ) and not ( $val >= $value ) ) )
		{
			if (defined $cap_baseline && $query =~ m{/\*\s*ExcuseIfCapped\s*\*/}io) {
				my $now = refusals($executor->dbh());
				if (defined $now && $now > $cap_baseline) {
					$excused++;
					say("CheckFieldValue: failed check excused, the memory cap refused a statement of this session ($excused so far). Query: "
						. substr($query, 0, 300)) if $excused == 1 || $excused % 100 == 0;
					return STATUS_OK;
				}
			}
			if (defined $known_bug) {
				my $ok = GenTest::VectorQuery::known_bug_outcome($known_bug, 0,
					"row ".($r + 1)." result ".(defined $val ? $val : 'NULL')." does not meet the condition $sign $value. Query: $query");
				return STATUS_OK if $ok;
			}
			say("ERROR: For row " . ( $r + 1 ) . " result " . (defined $val ? $val : 'NULL') . " does not meet the condition $sign $value");
			# Say WHICH statement failed: in a long multi-rule run the number alone cannot be traced
			# back to a rule (a spurious failure and a real one look identical without it).
			my $shown = $query; $shown =~ s/\s+/ /g; $shown = substr($shown, 0, 1500).' ...[truncated]' if length($shown) > 1500;
			say("Failing statement: $shown");
			my $rowset = '';
			foreach my $i ( 0..$#$values ) 
			{
				$rowset .= " [" . ($i + 1 ) . "] : " . $result->data()->[$r]->[$i] . ";";
			}
			say("Full row:$rowset");
			return STATUS_ENVIRONMENT_FAILURE;
		}
	}
	if (defined $known_bug) {
		if (defined $witness_field) {
			my $w = $result->data()->[0]->[$witness_field - 1];
			return STATUS_OK unless defined $w && $w > 0;	# vacuous pass: say nothing
		}
		my $ok = GenTest::VectorQuery::known_bug_outcome($known_bug, 1, "condition $sign $value met. Query: $query");
		return STATUS_ENVIRONMENT_FAILURE unless $ok;
	}
	return STATUS_OK;
}

1;
