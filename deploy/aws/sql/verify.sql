-- Run as petclinic_app after the single initialization, never as the app's admin.
SELECT DATABASE() AS database_name, CURRENT_USER() AS authenticated_account;
SHOW SESSION STATUS LIKE 'Ssl_version';
SHOW SESSION STATUS LIKE 'Ssl_cipher';
SHOW GRANTS;
SELECT 'vets' AS table_name, COUNT(*) AS row_count FROM vets
UNION ALL SELECT 'specialties', COUNT(*) FROM specialties
UNION ALL SELECT 'vet_specialties', COUNT(*) FROM vet_specialties
UNION ALL SELECT 'types', COUNT(*) FROM types
UNION ALL SELECT 'owners', COUNT(*) FROM owners
UNION ALL SELECT 'pets', COUNT(*) FROM pets
UNION ALL SELECT 'visits', COUNT(*) FROM visits;
