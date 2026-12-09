-- Disposable QA database only.
CREATE FUNCTION pm_qa.link_sop(p text,r text,m text,c text,v int,dc text,dr text) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pm_qa AS $$ DECLARE st text; BEGIN
IF NOT pm_qa.allowed(p,ARRAY['PLANNER']) THEN RAISE EXCEPTION 'unauthorized' USING ERRCODE='42501'; END IF;
SELECT status INTO st FROM pm_qa.plans WHERE (plant,ris,pr,code,revision)=(p,r,m,c,v) FOR UPDATE;
IF st IS DISTINCT FROM 'DRAFT' OR NOT EXISTS(SELECT 1 FROM pm_qa.documents WHERE (plant,doc_code,revision)=(p,dc,dr) AND kind='SOP' AND status='APPROVED') THEN RAISE EXCEPTION 'draft and approved SOP required'; END IF;
INSERT INTO pm_qa.plan_sop VALUES(p,r,m,c,v,dc,dr);
INSERT INTO pm_qa.audit(plant,actor,action,after_row) VALUES(p,session_user,'SOP_LINK',jsonb_build_object('ris',r,'pr',m,'plan',c,'revision',v,'document',dc,'doc_revision',dr)); END $$;
CREATE FUNCTION pm_qa.require_sop() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pm_qa AS $$ BEGIN
IF NEW.status='APPROVED' AND NOT EXISTS(SELECT 1 FROM pm_qa.plan_sop s JOIN pm_qa.documents d ON (d.plant,d.doc_code,d.revision)=(s.plant,s.doc_code,s.doc_revision) WHERE (s.plant,s.ris,s.pr,s.code,s.revision)=(NEW.plant,NEW.ris,NEW.pr,NEW.code,NEW.revision) AND d.kind='SOP' AND d.status='APPROVED') THEN RAISE EXCEPTION 'approved SOP required'; END IF; RETURN NEW; END $$;
CREATE TRIGGER require_sop BEFORE UPDATE ON pm_qa.plans FOR EACH ROW EXECUTE FUNCTION pm_qa.require_sop();
CREATE TABLE pm_qa.sop_ack(order_id bigint PRIMARY KEY REFERENCES pm_qa.orders,actor name NOT NULL,doc_code text NOT NULL,doc_revision text NOT NULL,at timestamptz NOT NULL DEFAULT clock_timestamp());
ALTER TABLE pm_qa.sop_ack ENABLE ROW LEVEL SECURITY;
CREATE POLICY ack_read ON pm_qa.sop_ack FOR SELECT TO pm_client USING(EXISTS(SELECT 1 FROM pm_qa.orders o WHERE o.id=order_id));
GRANT SELECT ON pm_qa.sop_ack TO pm_client;
CREATE FUNCTION pm_qa.acknowledge_sop(oid bigint,dc text,dr text) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pm_qa AS $$ DECLARE o pm_qa.orders; BEGIN
SELECT * INTO o FROM pm_qa.orders WHERE id=oid FOR UPDATE;
IF NOT FOUND OR o.technician<>session_user OR o.status<>'PLANNED' OR NOT pm_qa.allowed(o.plant,ARRAY['TECH']) THEN RAISE EXCEPTION 'unauthorized' USING ERRCODE='42501'; END IF;
IF NOT EXISTS(SELECT 1 FROM pm_qa.plan_sop s JOIN pm_qa.documents d ON (d.plant,d.doc_code,d.revision)=(s.plant,s.doc_code,s.doc_revision) WHERE (s.plant,s.ris,s.pr,s.code,s.revision)=(o.plant,o.ris,o.pr,o.code,o.revision) AND s.doc_code=dc AND s.doc_revision=dr AND d.status='APPROVED') THEN RAISE EXCEPTION 'SOP revision unavailable'; END IF;
INSERT INTO pm_qa.sop_ack(order_id,actor,doc_code,doc_revision) VALUES(oid,session_user,dc,dr);
INSERT INTO pm_qa.audit(plant,actor,action,after_row) VALUES(o.plant,session_user,'SOP_ACK',jsonb_build_object('order',oid,'document',dc,'revision',dr)); END $$;
CREATE FUNCTION pm_qa.require_ack() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pm_qa AS $$ BEGIN
IF OLD.status='PLANNED' AND NEW.status='IN_PROGRESS' AND NOT EXISTS(SELECT 1 FROM pm_qa.sop_ack a JOIN pm_qa.plan_sop s ON (s.plant,s.ris,s.pr,s.code,s.revision)=(NEW.plant,NEW.ris,NEW.pr,NEW.code,NEW.revision) JOIN pm_qa.documents d ON (d.plant,d.doc_code,d.revision)=(s.plant,s.doc_code,s.doc_revision) WHERE a.order_id=NEW.id AND a.actor=NEW.technician AND (a.doc_code,a.doc_revision)=(s.doc_code,s.doc_revision) AND d.status='APPROVED') THEN RAISE EXCEPTION 'SOP acknowledgment required'; END IF; RETURN NEW; END $$;
CREATE TRIGGER require_ack BEFORE UPDATE ON pm_qa.orders FOR EACH ROW EXECUTE FUNCTION pm_qa.require_ack();
REVOKE ALL ON FUNCTION pm_qa.link_sop(text,text,text,text,int,text,text),pm_qa.acknowledge_sop(bigint,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION pm_qa.link_sop(text,text,text,text,int,text,text),pm_qa.acknowledge_sop(bigint,text,text) TO pm_client;
