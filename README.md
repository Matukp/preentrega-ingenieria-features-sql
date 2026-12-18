# Ingeniería de features con SQL analítico avanzado

Este proyecto transforma compras crudas de un e-commerce en un dataset de una
fila por cliente, listo para entrenar un modelo de predicción de abandono
(`churn`). La consulta está escrita para **PostgreSQL 14 o superior**.

## Archivos

- `features_churn.sql`: consulta principal de generación de features.
- `sample_data.sql`: esquema y datos mínimos para ejecutar una prueba completa.

## Modelo de datos esperado

La consulta usa dos tablas:

| Tabla | Campos utilizados |
| --- | --- |
| `customers` | `customer_id`, `signup_date` |
| `orders` | `order_id`, `customer_id`, `order_date`, `order_status`, `total_amount` |

Solo se consideran órdenes con estado `completed` o `delivered`, importes no
negativos y fecha anterior a la fecha de observación. La fecha de observación se
define como el día posterior a la última orden disponible, lo que hace que el
resultado sea reproducible y evita utilizar información futura.

## Features generadas

| Feature | Lógica | Utilidad para churn |
| --- | --- | --- |
| `recency_days` | Días entre la fecha de observación y la última compra válida. Si el cliente nunca compró, se asigna `9999`. | Una recencia alta suele indicar pérdida de interés o abandono. |
| `frequency` | Cantidad de pedidos únicos válidos realizados por el cliente. | Una frecuencia baja puede reflejar poco compromiso. |
| `monetary` | Importe total acumulado de las compras válidas. | Permite distinguir clientes de alto y bajo valor. |
| `avg_days_between_orders` | Promedio de días entre compras consecutivas, calculado con `LAG`. | Ayuda a detectar clientes que están demorando más que su ritmo habitual. |
| `last_complete_month_spend` | Gasto del último mes completo anterior a la fecha de observación. | Resume la actividad económica más reciente sin usar un mes parcial. |
| `historical_monthly_avg` | Promedio de gasto de los meses anteriores al último mes completo. Incluye en cero los meses sin compra. | Establece una línea base individual para cada cliente. |
| `spend_trend_delta` | Gasto del último mes completo menos el promedio mensual histórico. | Un valor negativo señala una caída reciente que puede anticipar churn. |

Los clientes sin compras se conservan gracias al `LEFT JOIN` desde `customers`.
Sus agregaciones se completan con cero mediante `COALESCE`; en recencia se usa
`9999` para representar de forma explícita que nunca realizaron una compra.

## SQL analítico utilizado

La consulta utiliza varias funciones de ventana:

- `LAG` obtiene la fecha de la compra anterior por cliente.
- `SUM OVER` calcula el gasto acumulado en orden temporal.
- `AVG OVER` calcula el promedio de gasto de los meses históricos.
- `RANK` identifica el último mes completo de cada cliente.

Todas las ventanas usan `PARTITION BY customer_id`, por lo que los cálculos de
un cliente nunca se mezclan con los de otro.

## Cómo ejecutar

Con PostgreSQL y `psql` instalados, desde la raíz del repositorio:

```bash
psql -d nombre_base -f sample_data.sql
psql -d nombre_base -f features_churn.sql
```

El primer comando recrea las tablas de demostración, por lo que debe ejecutarse
solo en una base de prueba. En una base real, basta con adaptar los nombres de
tablas o columnas de `features_churn.sql` al esquema existente.

## Decisiones para evitar sesgos

- Se excluyen órdenes canceladas o pendientes porque no representan ingresos
  confirmados.
- Se excluyen importes negativos para evitar mezclar devoluciones con compras;
  si el negocio desea modelar devoluciones, conviene crear una feature separada.
- La tendencia usa el último mes **completo**, no el mes en curso.
- El calendario mensual incluye meses sin compras con gasto cero, evitando que
  el promedio histórico quede artificialmente alto.
- La fecha de observación centraliza el corte temporal y reduce el riesgo de
  fuga de información hacia el modelo.

## Adaptación a producción

Para ejecutar la consulta periódicamente, la fecha de observación puede
reemplazarse por un parámetro del pipeline (por ejemplo, `:observation_date`).
También se recomienda crear índices sobre `orders(customer_id, order_date)` y
`orders(order_status)` cuando la tabla de órdenes sea grande.
