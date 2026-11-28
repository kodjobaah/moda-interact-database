-- Support recipient-wide recovery retry admission without scanning every merchant.
CREATE INDEX "RecoveryOutreachAttempt_recipient_idx"
  ON commerce."RecoveryOutreachAttempt"("recipient");
