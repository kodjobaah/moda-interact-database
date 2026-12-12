BEGIN;

CREATE OR REPLACE FUNCTION support.reject_operational_incident_event_mutation()
RETURNS trigger LANGUAGE plpgsql
SET search_path = pg_catalog
AS $$
BEGIN
  IF TG_OP = 'DELETE' AND EXISTS (
    SELECT 1 FROM support."OperationalIncident" incident
    WHERE incident.id = OLD."incidentId"
      AND incident."shopId" = commerce.shop_removal_history_scope()
  ) THEN
    RETURN OLD;
  END IF;
  RAISE EXCEPTION 'operational incident history is append-only' USING ERRCODE = '23514';
END;
$$;

CREATE FUNCTION commerce.execute_shop_removal_incident_command()
RETURNS trigger LANGUAGE plpgsql
SET search_path = pg_catalog
AS $$
BEGIN
  -- The history trigger sorts before this trigger and obtains the claim locks.
  -- Re-read the scoped view in case the claim has since expired.
  IF NOT EXISTS (
    SELECT 1 FROM commerce.shop_removal_history_command command
    WHERE command.id = OLD.id AND command."scopeShopId" = OLD."scopeShopId"
      AND command."removalAttemptId" = OLD."removalAttemptId"
  ) THEN
    RAISE EXCEPTION 'Shop removal incident claim is no longer valid' USING ERRCODE = '23514';
  END IF;
  DELETE FROM support."OperationalIncidentEvent" event
  USING support."OperationalIncident" incident
  WHERE event."incidentId" = incident.id AND incident."shopId" = OLD."scopeShopId";
  RETURN OLD;
END;
$$;

CREATE TRIGGER shop_removal_incident_command
INSTEAD OF DELETE ON commerce.shop_removal_history_command
FOR EACH ROW EXECUTE FUNCTION commerce.execute_shop_removal_incident_command();

COMMIT;
