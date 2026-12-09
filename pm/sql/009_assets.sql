CREATE FUNCTION pm_qa.save_asset(p text,r text,m text,s text,d text,q int) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pm_qa AS $$ BEGIN
IF NOT pm_qa.allowed(p,ARRAY['PLANNER']) THEN RAISE EXCEPTION 'unauthorized' USING ERRCODE='42501'; END IF;
IF length(trim(r))=0 OR m !~ '^PR-[0-9]+$' THEN RAISE EXCEPTION 'invalid asset'; END IF;
INSERT INTO pm_qa.modules VALUES(p,r,m) ON CONFLICT DO NOTHING;
IF s IS NOT NULL THEN
IF length(trim(s))=0 OR length(trim(coalesce(d,'')))=0 OR q IS NULL OR q<1 THEN RAISE EXCEPTION 'invalid SP'; END IF;
INSERT INTO pm_qa.sp_catalog VALUES(p,s,d) ON CONFLICT(plant,sp) DO UPDATE SET description=excluded.description;
INSERT INTO pm_qa.installed_sp VALUES(p,r,m,s,q) ON CONFLICT(plant,ris,pr,sp) DO UPDATE SET quantity=excluded.quantity;
END IF;
INSERT INTO pm_qa.audit(plant,actor,action,after_row) VALUES(p,session_user,'ASSET_SAVE',jsonb_build_object('ris',r,'pr',m,'sp',s,'description',d,'quantity',q)); END $$;
REVOKE ALL ON FUNCTION pm_qa.save_asset(text,text,text,text,text,int) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION pm_qa.save_asset(text,text,text,text,text,int) TO pm_client;
