-- QA only; apply after 002 in disposable database.
CREATE TABLE pm_qa.sp_catalog(plant text,sp text,description text NOT NULL,PRIMARY KEY(plant,sp));
CREATE TABLE pm_qa.installed_sp(plant text,ris text,pr text,sp text,quantity int NOT NULL CHECK(quantity>0),PRIMARY KEY(plant,ris,pr,sp),FOREIGN KEY(plant,ris,pr) REFERENCES pm_qa.modules,FOREIGN KEY(plant,sp) REFERENCES pm_qa.sp_catalog);
CREATE TABLE pm_qa.plan_tasks(plant text,ris text,pr text,code text,revision int,task_id text,description text NOT NULL,sp text,PRIMARY KEY(plant,ris,pr,code,revision,task_id),FOREIGN KEY(plant,ris,pr,code,revision) REFERENCES pm_qa.plans,FOREIGN KEY(plant,ris,pr,sp) REFERENCES pm_qa.installed_sp);
ALTER TABLE pm_qa.sp_catalog ENABLE ROW LEVEL SECURITY;
ALTER TABLE pm_qa.installed_sp ENABLE ROW LEVEL SECURITY;
ALTER TABLE pm_qa.plan_tasks ENABLE ROW LEVEL SECURITY;
CREATE POLICY catalog_read ON pm_qa.sp_catalog FOR SELECT TO pm_client USING(pm_qa.allowed(plant,ARRAY['PLANNER','SUPERVISOR','TECH','AUDITOR']));
CREATE POLICY installed_read ON pm_qa.installed_sp FOR SELECT TO pm_client USING(pm_qa.allowed(plant,ARRAY['PLANNER','SUPERVISOR','TECH','AUDITOR']));
CREATE POLICY plan_tasks_read ON pm_qa.plan_tasks FOR SELECT TO pm_client USING(pm_qa.allowed(plant,ARRAY['PLANNER','SUPERVISOR','TECH','AUDITOR']));
GRANT SELECT ON pm_qa.sp_catalog,pm_qa.installed_sp,pm_qa.plan_tasks TO pm_client;
CREATE FUNCTION pm_qa.add_plan_task(p text,r text,m text,c text,v int,tid text,descr text,s text) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pm_qa AS $$ DECLARE st text; BEGIN
IF NOT pm_qa.allowed(p,ARRAY['PLANNER']) THEN RAISE EXCEPTION 'unauthorized' USING ERRCODE='42501'; END IF;
SELECT status INTO st FROM pm_qa.plans WHERE plant=p AND ris=r AND pr=m AND code=c AND revision=v FOR UPDATE;
IF st IS DISTINCT FROM 'DRAFT' THEN RAISE EXCEPTION 'draft required'; END IF;
INSERT INTO pm_qa.plan_tasks VALUES(p,r,m,c,v,tid,descr,s);
INSERT INTO pm_qa.audit(plant,actor,action,after_row) VALUES(p,session_user,'PLAN_TASK',jsonb_build_object('ris',r,'pr',m,'code',c,'revision',v,'task',tid,'sp',s)); END $$;
CREATE FUNCTION pm_qa.require_checklist() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pm_qa AS $$ BEGIN IF NEW.status='APPROVED' AND NOT EXISTS(SELECT 1 FROM pm_qa.plan_tasks t WHERE (t.plant,t.ris,t.pr,t.code,t.revision)=(NEW.plant,NEW.ris,NEW.pr,NEW.code,NEW.revision)) THEN RAISE EXCEPTION 'approved checklist required'; END IF; RETURN NEW; END $$;
CREATE TRIGGER require_checklist BEFORE UPDATE ON pm_qa.plans FOR EACH ROW EXECUTE FUNCTION pm_qa.require_checklist();
REVOKE EXECUTE ON FUNCTION pm_qa.create_order(text,text,text,text,int,date,name,jsonb) FROM pm_client;
CREATE FUNCTION pm_qa.create_approved_order(p text,r text,m text,c text,v int,d date,t name) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pm_qa AS $$ DECLARE items jsonb; BEGIN SELECT jsonb_agg(jsonb_build_object('id',task_id,'description',description,'sp',sp)) INTO items FROM pm_qa.plan_tasks WHERE (plant,ris,pr,code,revision)=(p,r,m,c,v); RETURN pm_qa.create_order(p,r,m,c,v,d,t,items); END $$;
CREATE TABLE pm_qa.inspection_history(id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,order_id bigint,task_id text,actor name NOT NULL,reference text NOT NULL,result text NOT NULL CHECK(result IN ('PASS','FAIL')),correction text,at timestamptz NOT NULL DEFAULT clock_timestamp(),FOREIGN KEY(order_id,task_id) REFERENCES pm_qa.tasks);
ALTER TABLE pm_qa.inspection_history ENABLE ROW LEVEL SECURITY;
CREATE POLICY inspection_read ON pm_qa.inspection_history FOR SELECT TO pm_client USING(EXISTS(SELECT 1 FROM pm_qa.orders o WHERE o.id=order_id));
GRANT SELECT ON pm_qa.inspection_history TO pm_client;
REVOKE EXECUTE ON FUNCTION pm_qa.record_evidence(bigint,text,text,text) FROM pm_client;
CREATE FUNCTION pm_qa.inspect(oid bigint,tid text,ref text,res text,fix text DEFAULT NULL) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pm_qa AS $$ DECLARE o pm_qa.orders; previous text; BEGIN
SELECT * INTO o FROM pm_qa.orders WHERE id=oid FOR UPDATE;
IF NOT FOUND OR o.status<>'IN_PROGRESS' OR o.technician<>session_user OR NOT pm_qa.allowed(o.plant,ARRAY['TECH']) THEN RAISE EXCEPTION 'unauthorized' USING ERRCODE='42501'; END IF;
IF ref IS NULL OR length(trim(ref))=0 THEN RAISE EXCEPTION 'evidence required'; END IF;
SELECT result INTO previous FROM pm_qa.evidence WHERE order_id=oid AND task_id=tid;
IF previous='FAIL' AND (fix IS NULL OR length(trim(fix))=0) THEN RAISE EXCEPTION 'corrective action required'; END IF;
INSERT INTO pm_qa.inspection_history(order_id,task_id,actor,reference,result,correction) VALUES(oid,tid,session_user,ref,res,fix);
INSERT INTO pm_qa.evidence(order_id,task_id,actor,reference,result) VALUES(oid,tid,session_user,ref,res) ON CONFLICT(order_id,task_id) DO UPDATE SET actor=EXCLUDED.actor,reference=EXCLUDED.reference,result=EXCLUDED.result,at=clock_timestamp();
INSERT INTO pm_qa.audit(plant,actor,action,after_row) VALUES(o.plant,session_user,'INSPECTION',jsonb_build_object('id',oid,'task',tid,'result',res,'correction',fix)); END $$;
REVOKE ALL ON FUNCTION pm_qa.add_plan_task(text,text,text,text,int,text,text,text),pm_qa.create_approved_order(text,text,text,text,int,date,name),pm_qa.inspect(bigint,text,text,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION pm_qa.add_plan_task(text,text,text,text,int,text,text,text),pm_qa.create_approved_order(text,text,text,text,int,date,name),pm_qa.inspect(bigint,text,text,text,text) TO pm_client;
