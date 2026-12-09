-- QA only; no real documents or storage credentials.
CREATE TABLE pm_qa.documents(plant text,doc_code text,revision text,title text NOT NULL,kind text NOT NULL CHECK(kind IN ('SOP','MACHINE_MANUAL','MODULE_MANUAL','DATASHEET','DRAWING','SAFETY')),status text NOT NULL CHECK(status IN ('DRAFT','APPROVED','SUPERSEDED','WITHDRAWN')),locator text NOT NULL CHECK(locator ~ '^qa-private/[A-Za-z0-9/_-]+[.]pdf$'),sha256 text NOT NULL CHECK(sha256 ~ '^[0-9a-f]{64}$'),PRIMARY KEY(plant,doc_code,revision));
CREATE TABLE pm_qa.plan_sop(plant text,ris text,pr text,code text,revision int,doc_code text NOT NULL,doc_revision text NOT NULL,PRIMARY KEY(plant,ris,pr,code,revision),FOREIGN KEY(plant,ris,pr,code,revision) REFERENCES pm_qa.plans,FOREIGN KEY(plant,doc_code,doc_revision) REFERENCES pm_qa.documents);
CREATE TABLE pm_qa.manual_links(id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,plant text NOT NULL,ris text NOT NULL,pr text,sp text,doc_code text NOT NULL,doc_revision text NOT NULL,FOREIGN KEY(plant,ris,pr) REFERENCES pm_qa.modules,FOREIGN KEY(plant,ris,pr,sp) REFERENCES pm_qa.installed_sp,FOREIGN KEY(plant,doc_code,doc_revision) REFERENCES pm_qa.documents,CHECK(sp IS NULL OR pr IS NOT NULL));
ALTER TABLE pm_qa.documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE pm_qa.plan_sop ENABLE ROW LEVEL SECURITY;
ALTER TABLE pm_qa.manual_links ENABLE ROW LEVEL SECURITY;
CREATE POLICY doc_read ON pm_qa.documents FOR SELECT TO pm_client USING(pm_qa.allowed(plant,ARRAY['PLANNER','SUPERVISOR','TECH','AUDITOR']));
CREATE POLICY sop_read ON pm_qa.plan_sop FOR SELECT TO pm_client USING(pm_qa.allowed(plant,ARRAY['PLANNER','SUPERVISOR','TECH','AUDITOR']));
CREATE POLICY manual_read ON pm_qa.manual_links FOR SELECT TO pm_client USING(pm_qa.allowed(plant,ARRAY['PLANNER','SUPERVISOR','TECH','AUDITOR']));
GRANT SELECT(plant,doc_code,revision,title,kind,status,sha256) ON pm_qa.documents TO pm_client;
GRANT SELECT ON pm_qa.plan_sop,pm_qa.manual_links TO pm_client;
-- Enforcement, controlled writes, document delivery and RIS-only reference validation require next migration and fixtures.
