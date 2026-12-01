{{ config(
    tags="fivetran_validations",
    enabled=var('fivetran_validation_tests_enabled', false) and var('shopify_api', 'rest') == 'rest'
) }}

-- Seeded fulfillment cases (orders 2669509541985, 2669516488801, 2674098602081):
--   inventory item 43985397448740: 1-unit line, one successful fulfillment at 8777748
--   inventory item 43985397547044: 1-unit line, cancelled then re-shipped at 8777748
--   inventory item 43985397579812: 2-unit line split 1/1 across 8777748 and 7748, with a 1-unit refund
with expected as (

    {% if var('shopify_using_fulfillment_order_line', true) %}
    select 43985397448740 as inventory_item_id, 8777748 as location_id, 1 as quantity_sold, 4.4 as subtotal_sold, 0 as quantity_sold_refunds, 0 as subtotal_sold_refunds, 1 as count_fulfillment_success, 0 as count_fulfillment_cancelled
    union all select 43985397547044, 8777748, 1, 2.8, 0, 0, 1, 1
    union all select 43985397579812, 8777748, 1, 2.8, 0.5, 0.7, 1, 0
    union all select 43985397579812, 7748, 1, 2.8, 0.5, 0.7, 1, 0
    {% else %}
    -- fallback: each line counts in full once at every location that fulfilled part of its order
    select 43985397448740 as inventory_item_id, 8777748 as location_id, 1 as quantity_sold, 4.4 as subtotal_sold, 0 as quantity_sold_refunds, 0 as subtotal_sold_refunds, 1 as count_fulfillment_success, 0 as count_fulfillment_cancelled
    union all select 43985397547044, 8777748, 1, 2.8, 0, 0, 1, 1
    union all select 43985397579812, 8777748, 2, 5.6, 1, 1.4, 1, 0
    union all select 43985397579812, 7748, 2, 5.6, 1, 1.4, 1, 0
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
    from {{ ref('shopify__inventory_levels') }}
    where inventory_item_id in (43985397448740, 43985397547044, 43985397579812)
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
