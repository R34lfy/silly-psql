create schema if not exists rga;
set search_path to rga;

create domain rga.sample_code as varchar(20)
    not null
    constraint sample_code_fmt_ch check (value ~* '^[A-Z]{2,4}-[0-9]{4,8}$');

create domain rga.sample_type as varchar(30)
    not null
    constraint sample_type_ch check (value in
        ('blood', 'saliva', 'tissue', 'hair', 'bone marrow', 'DNA extract'));

create domain rga.past_date as date
    not null
    constraint past_date_ch check (value between date '1990-01-01' and current_date);

create table rga.researchers (
    id serial,
    fio varchar(150) not null,
    organization varchar(200) not null,
    inserted_at timestamp not null default now(),
    deleted_at timestamp,
    constraint researchers_id_pk primary key (id),
    constraint researchers_fio_ch check (length(trim(fio)) >= 5),
    constraint researchers_fio_org_ex exclude using btree (
        lower(fio) with =,
        lower(organization) with =
    )
);

create table rga.samples (
    id serial,
    sample_uuid uuid not null default gen_random_uuid(),
    sample_code rga.sample_code,
    sample_type rga.sample_type,
    received_date rga.past_date,
    inserted_at timestamp not null default now(),
    deleted_at timestamp,
    constraint samples_id_pk primary key (id),
    constraint samples_uuid_un unique (sample_uuid),
    constraint samples_code_un unique (sample_code),
    constraint samples_code_ex exclude using btree (lower(sample_code) with =)
);

create table rga.studies (
    id serial,
    sample_id integer not null,
    researcher_id integer not null,
    study_date rga.past_date,
    method varchar(100) not null,
    result text not null,
    inserted_at timestamp not null default now(),
    deleted_at timestamp,
    constraint studies_id_pk primary key (id),
    constraint studies_method_ch check (method in
        ('PCR', 'sequencing', 'NGS', 'microarray', 'FISH', 'karyotyping')),
    constraint studies_sample_fk foreign key (sample_id)
        references rga.samples (id)
        on update cascade on delete restrict,
    constraint studies_researcher_fk foreign key (researcher_id)
        references rga.researchers (id)
        on update cascade on delete restrict,
    constraint studies_sample_method_date_ex exclude using btree (
        sample_id with =,
        method with =,
        study_date with =
    )
);
