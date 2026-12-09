ALTER TABLE pm_qa.orders ADD COLUMN closed_at timestamptz;
UPDATE pm_qa.orders o SET closed_at=(SELECT min(a.at) FROM pm_qa.audit a WHERE a.plant=o.plant AND a.action='ORDER_TRANSITION' AND a.after_row->>'id'=o.id::text AND a.after_row->>'status'='CLOSED') WHERE o.status='CLOSED';
CREATE FUNCTION pm_qa.capture_closure() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN IF OLD.status<>'CLOSED' AND NEW.status='CLOSED' THEN NEW.closed_at=clock_timestamp(); END IF; RETURN NEW; END $$;
CREATE TRIGGER capture_closure BEFORE UPDATE ON pm_qa.orders FOR EACH ROW EXECUTE FUNCTION pm_qa.capture_closure();
