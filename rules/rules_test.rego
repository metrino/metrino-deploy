package trino_test

# What the rules in rules.rego promise. Written by hand: a change to rules.rego that lets a group see more must
# change a test here too, so it shows up in review. Run them with `just test`.
#
# The helpers used here (admin, analyst, table, column, can_select, visible, hidden) come from the Metrino
# chart's own tests, in opa/tests/helpers.rego inside the chart package.

test_admins_read_everything if {
	can_select(admin, table("any_catalog", "any_schema", "any_table"))
}

test_other_groups_read_nothing_by_default if {
	not can_select(analyst, table("any_catalog", "any_schema", "any_table"))
}
