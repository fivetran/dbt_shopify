{{ config(
    tags="fivetran_validations",
    enabled=var('fivetran_validation_tests_enabled', false) and var('shopify_api', 'rest') == 'graphql'
) }}

-- Seeded fulfillment cases (order 900001, fulfillments 900101-900104):
--   inventory item 8001: 1-unit line, cancelled then re-shipped at location 3001
--   inventory item 8002: 2-unit line split 1/1 across locations 3001 and 3003, with a 1-unit refund
with expected as (

    {% if var('shopify_gql_using_fulfillment_line_item', true) %}
    select 8001 as inventory_item_id, 3001 as location_id, 1 as quantity_sold, 19.99 as subtotal_sold, 0 as quantity_sold_refunds, 0 as subtotal_sold_refunds, 1 as count_fulfillment_success, 1 as count_fulfillment_cancelled
    union all select 8002, 3001, 1, 19.99, 0.5, 0.7, 1, 0
    union all select 8002, 3003, 1, 19.99, 0.5, 0.7, 1, 0
    {% else %}
    -- fallback: each line counts in full once at every location that fulfilled part of its order
    select 8001 as inventory_item_id, 3001 as location_id, 1 as quantity_sold, 19.99 as subtotal_sold, 0 as quantity_sold_refunds, 0 as subtotal_sold_refunds, 2 as count_fulfillment_success, 1 as count_fulfillment_cancelled
    union all select 8002, 3001, 2, 39.98, 1, 1.4, 2, 1
    union all select 8002, 3003, 2, 39.98, 1, 1.4, 1, 0
    {% endif %}
),

actual as (

    select
        inventory_item_id,
        location_id,
        quantity_sold,
        subtotal_sold,
        quantity_sold_refunds,
        subtotal_sold_refunds,
        count_fulfillment_success,
        count_fulfillment_cancelled
    from {{ ref('shopify_gql__inventory_levels') }}
    where inventory_item_id in (8001, 8002)
        and (quantity_sold != 0 or count_fulfillment_success + count_fulfillment_cancelled > 0)
),

final as (

    select
        coalesce(expected.inventory_item_id, actual.inventory_item_id) as inventory_item_id,
        coalesce(expected.location_id, actual.location_id) as location_id,
        expected.quantity_sold as expected_quantity_sold,
        actual.quantity_sold as actual_quantity_sold,
        expected.subtotal_sold as expected_subtotal_sold,
        actual.subtotal_sold as actual_subtotal_sold,
        expected.quantity_sold_refunds as expected_quantity_sold_refunds,
        actual.quantity_sold_refunds as actual_quantity_sold_refunds,
        expected.subtotal_sold_refunds as expected_subtotal_sold_refunds,
        actual.subtotal_sold_refunds as actual_subtotal_sold_refunds
    from expected
    full outer join actual
        on expected.inventory_item_id = actual.inventory_item_id
        and expected.location_id = actual.location_id
    where expected.inventory_item_id is null
        or actual.inventory_item_id is null
        or expected.quantity_sold != actual.quantity_sold
        or abs(expected.subtotal_sold - actual.subtotal_sold) > 0.001
        or abs(expected.quantity_sold_refunds - actual.quantity_sold_refunds) > 0.001
        or abs(expected.subtotal_sold_refunds - actual.subtotal_sold_refunds) > 0.001
        or expected.count_fulfillment_success != actual.count_fulfillment_success
        or expected.count_fulfillment_cancelled != actual.count_fulfillment_cancelled
)

select *
from final
