Feature: xsquad

  Scenario: is_protected reads the tasks as they are at the call
    Given every squad of the game and the protection options AlifeGuard's online guard passes
    When a mod asks is_protected for each squad
    Then each answer and reason is the one the old code gave, and find_squads skips the same protected squads
    Fail: an answer or a reason differs from the old code, or the cost per call rises beyond the variation between rounds
    Result: 2027-01-01 PASS on anomaly-pc through testzone-send against xlibs 69dda48: 572 squads, 208 protected, every answer and reason the same, find_squads skipping the same count.
      The task check over 572 squads took 0.99, 0.73 and 0.67 ms against 0.96, 0.78 and 0.69 in three rounds. With two stand-in tasks, one naming a squad and one a member of another, both versions answer current_target for both and the same for all 569 squads, 0.727 ms against 0.725 ms, best of 6 alternating rounds.
