#!/usr/bin/env python3
"""Negative checks for campaign verdicts: a TB PASS is not sufficient evidence."""
import tempfile
from pathlib import Path
import unittest
from run_state_faults import ROOT, parse_trial

class CampaignOracleTests(unittest.TestCase):
    def classify(self, *, injection=True, csr='00000000', detected=False,
                 signature=True, x3=1, frames=None, bad_frame=False, recoveries=1, end_error="000"):
        tag='state-crc-csr-mscratch-c0-t64'
        row=['bench',tag,'bench-periodic' if frames is not None else 'bench-crc',
             '+FI_TARGET=csr +FI_CSR_GOLD=00000000']
        lines=['TEST_PASS',f'[FI-RESULT] x3={x3} agree=1 inj_cyc=100 det_cyc={9265 if detected else -1} rcv_start={9266 if detected else -1} rcv_done={9306 if detected else -1} rcv_fall={9307 if detected else -1} rcv_count={recoveries if detected else 0} reason=-',
               f'[FI-CSR] reg=mscratch c0={csr} c1={csr} c2={csr}',
               '[BENCH-RESULT] cycles=10000 elapsed_ns=40000 period_ns=4 frames=0',
               '[SIGNATURE] PASS words=128 copies=3' if signature else 'TEST_FAIL [SIGNATURE] word 0: got 00000000, expected 00000001']
        lines.append(f'[FI] end state : cores agree=1 (diffs 0), non-target cores agree=1, error_o now=0b{end_error}')
        lines.append(f'[FI] counts    : recover_en rises {recoveries if detected else 0} (expected from schedule: -1, -1 = not predicted), falls {1 if detected else 0}, done pulses {1 if detected else 0}')
        if injection:lines.append('[FI-INJECT] target=csr reg=mscratch confirmed=1 bench_active=1 pre=00000000 post=00000010 observed=00000010 core=0 bit=4 cycle=100')
        for index in range(frames or 0):
            lines.append(f'[BENCH-FRAME] index={index} cycles=80 response=90 jitter=10 deadline=100 miss=0')
            for word in range(12):lines.append(f'[BENCH-FRAME-SIG] index={index} copy={word//4} word={word%4} match={int(not(bad_frame and index==0 and word==0))}')
        with tempfile.TemporaryDirectory(dir=ROOT/'build') as tmp:
            work=Path(tmp);logs=work/'worker-0/logs';logs.mkdir(parents=True)
            (logs/(tag+'_1.log')).write_text('\n'.join(lines)+'\n')
            return parse_trial(row,work)

    def test_missing_injection_is_invalid(self):
        self.assertEqual(self.classify(injection=False)['classification'],'invalid')

    def test_consensus_does_not_replace_csr_reference(self):
        self.assertEqual(self.classify(csr='00000010')['classification'],'latent_state_error')

    def test_wrong_signature_overrides_test_pass(self):
        self.assertEqual(self.classify(signature=False)['classification'],'silent_output_failure')

    def test_reported_trap_is_not_silent_corruption(self):
        self.assertEqual(self.classify(signature=False,x3=7)['classification'],'undetected_execution_failure')

    def test_late_detection_is_not_discarded(self):
        self.assertEqual(self.classify(detected=True)['classification'],'detected_recovered')

    def test_first_done_does_not_hide_unfinished_second_recovery(self):
        self.assertEqual(self.classify(detected=True,recoveries=2)['classification'],'detected_without_recovery')

    def test_final_voter_error_is_not_masking(self):
        self.assertEqual(self.classify(end_error='001')['classification'],'state_or_monitor_failure')

    def test_every_periodic_job_matters(self):
        self.assertEqual(self.classify(frames=5,bad_frame=True)['classification'],'silent_output_failure')
        self.assertEqual(self.classify(frames=4)['classification'],'timing_protocol_failure')

if __name__=='__main__':unittest.main()
