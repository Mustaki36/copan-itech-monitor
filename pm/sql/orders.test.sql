\set ON_ERROR_STOP on
SET SESSION AUTHORIZATION qa_supervisor;
SELECT pm_qa.create_order('A','QA-001','PR-0001','P',1,'2026-12-18','qa_tech','[{"id":"T1","description":"Inspect","sp":"QA-SP"}]'::jsonb);
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION qa_outside;
DO $$ BEGIN IF EXISTS(SELECT 1 FROM pm_qa.orders) THEN RAISE EXCEPTION 'cross plant read'; END IF; BEGIN PERFORM pm_qa.transition(1,'IN_PROGRESS'); RAISE EXCEPTION 'unauthorized transition'; EXCEPTION WHEN insufficient_privilege THEN NULL; END; END $$;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION qa_tech;
SELECT pm_qa.transition(1,'IN_PROGRESS');
DO $$ BEGIN BEGIN PERFORM pm_qa.transition(1,'REVIEW'); RAISE EXCEPTION 'missing evidence accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END; END $$;
SELECT pm_qa.record_evidence(1,'T1','QA-E','PASS');
SELECT pm_qa.transition(1,'REVIEW');
DO $$ BEGIN BEGIN PERFORM pm_qa.transition(1,'CLOSED'); RAISE EXCEPTION 'self closure accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END; END $$;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION qa_supervisor;
SELECT pm_qa.transition(1,'CLOSED');
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pm_qa.orders WHERE status='CLOSED' AND reviewer=session_user) OR (SELECT count(*) FROM pm_qa.audit)<>7 THEN RAISE EXCEPTION 'closure or audit missing'; END IF; END $$;
RESET SESSION AUTHORIZATION;
SELECT 'PASS isolated PM order lifecycle';
