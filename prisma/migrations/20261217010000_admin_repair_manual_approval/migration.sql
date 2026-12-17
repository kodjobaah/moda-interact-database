ALTER TABLE billing."AdminRecoveryRepair"
  DROP CONSTRAINT "AdminRecoveryRepair_state_check",
  ADD CONSTRAINT "AdminRecoveryRepair_state_check"
    CHECK (state IN ('REQUESTED', 'AWAITING_APPROVAL', 'REPAIRED', 'QUEUED', 'DELIVERED', 'NOT_SENT', 'HELD'));
