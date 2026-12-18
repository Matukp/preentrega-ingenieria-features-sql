/*
Dataset de features de comportamiento para un modelo de churn.

Motor: PostgreSQL 14+
Tablas esperadas:
  customers(customer_id, signup_date)
  orders(order_id, customer_id, order_date, order_status, total_amount)

La fecha de observacion es el dia posterior a la ultima orden registrada. Solo se
usan compras anteriores a esa fecha para evitar fuga de informacion (data leakage).
*/

WITH
parameters AS (
    SELECT
        COALESCE(MAX(order_date)::date + 1, CURRENT_DATE) AS observation_date
    FROM orders
),

valid_orders AS (
    SELECT
        o.order_id,
        o.customer_id,
        o.order_date::date AS order_date,
        o.total_amount::numeric(14, 2) AS total_amount
    FROM orders AS o
    CROSS JOIN parameters AS p
    WHERE o.order_status IN ('completed', 'delivered')
      AND o.order_date < p.observation_date
      AND o.total_amount >= 0
),

/* LAG permite calcular el tiempo transcurrido desde la compra anterior. */
orders_with_previous_date AS (
    SELECT
        vo.order_id,
        vo.customer_id,
        vo.order_date,
        vo.total_amount,
        LAG(vo.order_date) OVER (
            PARTITION BY vo.customer_id
            ORDER BY vo.order_date, vo.order_id
        ) AS previous_order_date,
        SUM(vo.total_amount) OVER (
            PARTITION BY vo.customer_id
            ORDER BY vo.order_date, vo.order_id
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ) AS cumulative_spend
    FROM valid_orders AS vo
),

customer_history AS (
    SELECT
        o.customer_id,
        MAX(o.order_date) AS last_order_date,
        COUNT(DISTINCT o.order_id) AS frequency,
        MAX(o.cumulative_spend) AS monetary,
        AVG(o.order_date - o.previous_order_date) AS avg_days_between_orders,
        MIN(DATE_TRUNC('month', o.order_date))::date AS first_purchase_month
    FROM orders_with_previous_date AS o
    GROUP BY o.customer_id
),

/*
Se crea un calendario mensual por cliente. Los meses sin compras quedan en cero,
por lo que el promedio historico no ignora periodos de inactividad.
*/
customer_month_grid AS (
    SELECT
        ch.customer_id,
        month_series.month_start::date AS month_start
    FROM customer_history AS ch
    CROSS JOIN parameters AS p
    CROSS JOIN LATERAL GENERATE_SERIES(
        ch.first_purchase_month,
        DATE_TRUNC('month', p.observation_date) - INTERVAL '1 month',
        INTERVAL '1 month'
    ) AS month_series(month_start)
),

monthly_spend AS (
    SELECT
        grid.customer_id,
        grid.month_start,
        COALESCE(SUM(vo.total_amount), 0)::numeric(14, 2) AS monthly_spend
    FROM customer_month_grid AS grid
    LEFT JOIN valid_orders AS vo
        ON vo.customer_id = grid.customer_id
       AND DATE_TRUNC('month', vo.order_date)::date = grid.month_start
    GROUP BY
        grid.customer_id,
        grid.month_start
),

monthly_behavior AS (
    SELECT
        ms.customer_id,
        ms.month_start,
        ms.monthly_spend,
        AVG(ms.monthly_spend) OVER (
            PARTITION BY ms.customer_id
            ORDER BY ms.month_start
            ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING
        ) AS prior_monthly_avg,
        RANK() OVER (
            PARTITION BY ms.customer_id
            ORDER BY ms.month_start DESC
        ) AS month_recency_rank
    FROM monthly_spend AS ms
),

latest_month_behavior AS (
    SELECT
        mb.customer_id,
        mb.monthly_spend AS last_complete_month_spend,
        COALESCE(mb.prior_monthly_avg, 0) AS historical_monthly_avg,
        mb.monthly_spend - COALESCE(mb.prior_monthly_avg, 0) AS spend_trend_delta
    FROM monthly_behavior AS mb
    WHERE mb.month_recency_rank = 1
)

SELECT
    c.customer_id,
    p.observation_date,
    COALESCE(p.observation_date - ch.last_order_date, 9999) AS recency_days,
    COALESCE(ch.frequency, 0) AS frequency,
    COALESCE(ch.monetary, 0)::numeric(14, 2) AS monetary,
    COALESCE(ch.avg_days_between_orders, 0)::numeric(10, 2)
        AS avg_days_between_orders,
    COALESCE(lmb.last_complete_month_spend, 0)::numeric(14, 2)
        AS last_complete_month_spend,
    COALESCE(lmb.historical_monthly_avg, 0)::numeric(14, 2)
        AS historical_monthly_avg,
    COALESCE(lmb.spend_trend_delta, 0)::numeric(14, 2)
        AS spend_trend_delta
FROM customers AS c
CROSS JOIN parameters AS p
LEFT JOIN customer_history AS ch
    ON ch.customer_id = c.customer_id
LEFT JOIN latest_month_behavior AS lmb
    ON lmb.customer_id = c.customer_id
ORDER BY c.customer_id;
