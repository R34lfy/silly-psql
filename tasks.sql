\pset pager off
\echo '1.4 Constraints (pg_constraint)'
select conrelid::regclass as table_name, conname, contype,
       pg_get_constraintdef(oid) as definition
from pg_constraint
where connamespace = 'rga'::regnamespace
order by 1, 3;

\echo '1.4 Constraint count by table and type'
select conrelid::regclass as table_name, contype,
       case contype when 'p' then 'PRIMARY KEY'
                    when 'f' then 'FOREIGN KEY'
                    when 'c' then 'CHECK'
                    when 'u' then 'UNIQUE'
                    when 'x' then 'EXCLUDE'
                    when 'n' then 'NOT NULL' end as meaning,
       count(*)
from pg_constraint
where connamespace = 'rga'::regnamespace
group by 1, 2 order by 1, 2;

\echo '1.5 Tables, indexes, sequences'
\dt rga.*
\di rga.*
\ds rga.*

\echo '1.6 Table columns'
\d rga.researchers
\d rga.samples
\d rga.studies

\echo '1.7 Full list of PostgreSQL types'
\dT+
select typname, typtype, typcategory from pg_type order by typname;

\echo '1.8 Column types of the created tables'
select table_name, column_name, data_type, udt_name, domain_name
from information_schema.columns
where table_schema = 'rga'
order by table_name, ordinal_position;

\echo '1.11 Table and index sizes'
\dt+ rga.*
\di+ rga.*

\echo '1.12 Last nextval value in the session'
select lastval();

\echo '1.13 Generated column'
alter table rga.samples
    add column received_year integer generated always as (extract(year from received_date)::int) stored;

select id, sample_code, received_date, received_year from rga.samples order by id;

\echo '1.14 Enum and composite type'
create type rga.result_status as enum ('positive', 'negative', 'uncertain');
create type rga.contact as (email varchar(100), phone varchar(20));

alter table rga.studies add column status rga.result_status;
alter table rga.researchers add column contact rga.contact;

update rga.studies set status = 'negative' where id in (1, 3, 6);
update rga.studies set status = 'positive' where id in (2, 4, 5);
update rga.studies set status = 'uncertain' where id in (7, 8);

update rga.researchers set contact = row('ivanov@rga.example', '+7-900-111-22-33')::rga.contact where id = 1;
update rga.researchers set contact = row('petrova@rga.example', '+7-900-222-33-44')::rga.contact where id = 2;

insert into rga.researchers (fio, organization, contact) values
    ('Orlova Anna Viktorovna', 'Skoltech', row('orlova@rga.example', '+7-900-333-44-55')::rga.contact);

insert into rga.studies (sample_id, researcher_id, study_date, method, result, status) values
    (8, 6, '2025-07-02', 'NGS', 'New sample, BRCA1/2 panel: no variants', 'negative');

\dT+ rga.*

select id, method, result, status from rga.studies order by id;

select fio, (contact).email, (contact).phone
from rga.researchers
where contact is not null
order by id;

\echo '1.15 Export data to CSV'
\copy rga.researchers to 'researchers.csv' csv header
\copy rga.samples to 'samples.csv' csv header
\copy rga.studies to 'studies.csv' csv header
