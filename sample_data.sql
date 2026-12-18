/* Datos pequenos para probar features_churn.sql en PostgreSQL 14+. */

DROP TABLE IF EXISTS orders;
DROP TABLE IF EXISTS customers;

CREATE TABLE customers (
    customer_id integer PRIMARY KEY,
    signup_date date NOT NULL
);

CREATE TABLE orders (
    order_id integer PRIMARY KEY,
    customer_id integer NOT NULL REFERENCES customers(customer_id),
    order_date date NOT NULL,
    order_status varchar(20) NOT NULL,
    total_amount numeric(14, 2) NOT NULL
);

INSERT INTO customers (customer_id, signup_date) VALUES
    (1, DATE '2024-01-10'),
    (2, DATE '2024-02-05'),
    (3, DATE '2024-03-12'),
    (4, DATE '2024-05-01');

INSERT INTO orders (
    order_id,
    customer_id,
    order_date,
    order_status,
    total_amount
) VALUES
    (101, 1, DATE '2024-01-15', 'completed', 100.00),
    (102, 1, DATE '2024-02-20', 'delivered', 150.00),
    (103, 1, DATE '2024-04-05', 'completed', 80.00),
    (104, 1, DATE '2024-05-18', 'cancelled', 999.00),
    (201, 2, DATE '2024-02-12', 'completed', 50.00),
    (202, 2, DATE '2024-04-22', 'delivered', 200.00),
    (203, 2, DATE '2024-05-27', 'completed', 250.00),
    (301, 3, DATE '2024-03-25', 'completed', 120.00),
    (302, 3, DATE '2024-05-30', 'pending', 75.00);
