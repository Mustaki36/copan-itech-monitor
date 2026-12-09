-- Disposable QA only.
ALTER TABLE pm_qa.documents ADD COLUMN creator name, ADD COLUMN approver name;
CREATE FUNCTION pm_qa.register_document(p text,c text,r text,t text,k text,h text) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pm_qa AS $$ BEGIN
IF NOT pm_qa.allowed(p,ARRAY['PLANNER']) THEN RAISE EXCEPTION 'unauthorized' USING ERRCODE='42501'; END IF;
INSERT INTO pm_qa.documents(plant,doc_code,revision,title,kind,status,locator,sha256,creator) VALUES(p,c,r,t,k,'DRAFT','qa-private/'||c||'/'||r||'.pdf',h,session_user);
INSERT INTO pm_qa.audit(plant,actor,action,after_row) VALUES(p,session_user,'DOCUMENT_DRAFT',jsonb_build_object('code',c,'revision',r,'sha256',h)); END $$;
CREATE FUNCTION pm_qa.approve_document(p text,c text,r text) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pm_qa AS $$ BEGIN
IF NOT pm_qa.allowed(p,ARRAY['SUPERVISOR']) THEN RAISE EXCEPTION 'unauthorized' USING ERRCODE='42501'; END IF;
UPDATE pm_qa.documents SET status='APPROVED',approver=session_user WHERE (plant,doc_code,revision)=(p,c,r) AND status='DRAFT' AND creator<>session_user;
IF NOT FOUND THEN RAISE EXCEPTION 'draft required'; END IF;
INSERT INTO pm_qa.audit(plant,actor,action,after_row) VALUES(p,session_user,'DOCUMENT_APPROVED',jsonb_build_object('code',c,'revision',r)); END $$;
CREATE TABLE pm_qa.task_document_refs(plant text,ris text,pr text,code text,revision int,task_id text,doc_code text,doc_revision text,page int CHECK(page>0),PRIMARY KEY(plant,ris,pr,code,revision,task_id,doc_code,doc_revision,page),FOREIGN KEY(plant,ris,pr,code,revision,task_id) REFERENCES pm_qa.plan_tasks,FOREIGN KEY(plant,doc_code,doc_revision) REFERENCES pm_qa.documents);
ALTER TABLE pm_qa.task_document_refs ENABLE ROW LEVEL SECURITY;
CREATE POLICY refs_read ON pm_qa.task_document_refs FOR SELECT TO pm_client USING(pm_qa.allowed(plant,ARRAY['PLANNER','SUPERVISOR','TECH','AUDITOR']));
GRANT SELECT ON pm_qa.task_document_refs TO pm_client;
REVOKE ALL ON FUNCTION pm_qa.register_document(text,text,text,text,text,text),pm_qa.approve_document(text,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION pm_qa.register_document(text,text,text,text,text,text),pm_qa.approve_document(text,text,text) TO pm_client;
