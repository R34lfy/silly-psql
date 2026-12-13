set search_path to rga;

insert into rga.researchers (fio, organization) values
    ('Ivanov Ivan Ivanovich', 'Institute of General Genetics RAS'),
    ('Petrova Maria Sergeevna', 'Research Centre for Medical Genetics'),
    ('Sidorov Alexey Petrovich', 'Moscow State University, Faculty of Biology'),
    ('Kuznetsova Elena Andreevna', 'Institute of Cytology and Genetics SB RAS'),
    ('Smirnov Dmitry Olegovich', 'Research Centre for Medical Genetics');

insert into rga.samples (sample_code, sample_type, received_date) values
    ('BL-000101', 'blood', '2024-01-15'),
    ('BL-000102', 'blood', '2024-01-16'),
    ('SL-000201', 'saliva', '2024-02-03'),
    ('TS-000301', 'tissue', '2024-03-10'),
    ('HR-000401', 'hair', '2024-03-21'),
    ('BM-000501', 'bone marrow', '2024-04-05'),
    ('DN-000601', 'DNA extract', '2024-05-12'),
    ('BL-000103', 'blood', '2025-06-30');

insert into rga.studies (sample_id, researcher_id, study_date, method, result) values
    (1, 1, '2024-01-20', 'PCR', 'No mutation detected'),
    (1, 2, '2024-01-25', 'sequencing', 'Variant c.35delG detected'),
    (2, 2, '2024-01-22', 'NGS', 'Panel of 50 genes: no pathogenic variants'),
    (3, 3, '2024-02-10', 'microarray', '22q11.2 deletion detected'),
    (4, 4, '2024-03-15', 'FISH', 'HER2 amplification'),
    (5, 1, '2024-03-28', 'PCR', 'Haplogroup H1'),
    (6, 5, '2024-04-12', 'karyotyping', '46,XY'),
    (7, 3, '2024-05-20', 'sequencing', 'Variant of uncertain significance (VUS)');
