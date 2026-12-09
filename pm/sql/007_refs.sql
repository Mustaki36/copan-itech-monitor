CREATE FUNCTION pm_qa.add_document_ref(p text,r text,m text,c text,v int,tid text,dc text,dr text,pg int) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pm_qa AS $$ DECLARE st text; BEGIN
IF NOT pm_qa.allowed(p,ARRAY['PLANNER']) THEN RAISE EXCEPTION 'unauthorized' USING ERRCODE='42501'; END IF;
SELECT status INTO st FROM pm_qa.plans WHERE (plant,ris,pr,code,revision)=(p,r,m,c,v) FOR UPDATE;
IF st IS DISTINCT FROM 'DRAFT' OR NOT EXISTS(SELECT 1 FROM pm_qa.documents WHERE (plant,doc_code,revision)=(p,dc,dr) AND status='APPROVED') THEN RAISE EXCEPTION 'draft and approved document required'; END IF;
INSERT INTO pm_qa.task_document_refs VALUES(p,r,m,c,v,tid,dc,dr,pg);
INSERT INTO pm_qa.audit(plant,actor,action,after_row) VALUES(p,session_user,'DOCUMENT_REF',jsonb_build_object('plan',c,'revision',v,'task',tid,'document',dc,'doc_revision',dr,'page',pg)); END $$;
REVOKE ALL ON FUNCTION pm_qa.add_document_ref(text,text,text,text,int,text,text,text,int) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION pm_qa.add_document_ref(text,text,text,text,int,text,text,text,int) TO pm_client;
