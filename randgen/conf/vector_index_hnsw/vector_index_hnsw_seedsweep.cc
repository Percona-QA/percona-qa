#
# combinations.pl config for the HNSW vector-index grammar: seed-diversity
# and concurrency sweep for an unattended multi-trial run. Each trial gets
# a genuinely fresh --seed=time (resolved at that trial's own invocation
# moment, so distinct across trials even though the dimension string is
# identical) instead of the implicit --seed=1 every prior run this session
# used. --post-gendata-sql is not in combinations.pl's auto-forwarded
# option whitelist, so it's folded into the fixed first dimension below
# instead of passed as a top-level combinations.pl flag.
#
# threads and validators are combined into ONE dimension (not two
# independent ones) because they are correlated: CheckFieldValue and
# VectorAnnExplain both include hard hard-assertion checks
# (ddl_churn_small's F7 aux-table count, snapshot_isolation_check's F5,
# ann_query_*'s F11) that are only trustworthy at --threads=1, per
# README.md's own documented caveat -- at --threads>1, two threads' own
# ddl_churn_small can race on the same DROP ("Can't DROP '%s'; check that
# column/key exists"), which then trips the aux-count assertion as a
# false STATUS_ENVIRONMENT_FAILURE with nothing actually wrong. Learned
# the hard way: an earlier version of this config paired threads=2/4 with
# both validators and combinations.pl (run without --force) aborted the
# whole sweep on the very first benign race. threads>1 trials here run
# with NO validators -- pure crash/hang/assert discovery via the
# reporters, not hard-assertion verification -- matching what threads>1
# is actually good for in this kit.
#
$combinations = [
	[
		'--seed=time --post-gendata-sql=conf/vector_index_hnsw/init_vectors_hnsw.sql --reporter=Backtrace,ErrorLog,QueryTimeout',
	],
	[
		'--threads=1 --validators=CheckFieldValue,VectorAnnExplain',
		'--threads=1 --validators=CheckFieldValue,VectorAnnExplain',
		'--threads=2',
		'--threads=4',
	],
]
