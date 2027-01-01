Feature: xsmart

  Scenario: get_npc_roles keeps a role answer only as long as the caller asks
    Given a trader whose roles a mod read with cache_duration 10, and a stored answer from before a job swap
    When the mod reads him again inside 10 s, after 10 s, and with no duration
    Then inside 10 s it gets the stored answer, after 10 s and with no duration it gets his role as it is now
    And every wrapper on the path, find_base_owner, is_service_npc and get_smart_*, answers as the old code did
    Fail: a stored answer past its duration, a stored answer with no duration, or a wrapper answering differently from the old code
    Result: 2027-01-01 PASS on anomaly-pc through testzone-send, trader 19475 in Cordon, the stored answer set to no roles to stand in for the job swap.
      Inside 10 s: no trader. After 10 s: trader. No duration: trader. find_base_owner and get_smart_trader, medic and mechanic on 21 smarts: the same answers as xlibs 69dda48.
      Cost, best of 5 rounds of 200: find_base_owner 24.7 us against 22.9, get_smart_trader over 21 smarts 13.7 us against 12.2.

  Scenario: get_faction_count reuses a level snapshot only inside the caller's duration
    Given a level snapshot a mod read with cache_duration 1
    When the smart's squads change and the mod asks with no duration
    Then it counts the smarts as they are now
    Fail: the count with no duration comes from the stored snapshot
    Result: 2027-01-01 PASS on anomaly-pc through testzone-send, the stored snapshot emptied to stand in for the change: live 3, with 1 on the stored snapshot 0, with none 3.
      Every stationed community of Cordon counts as with xlibs 69dda48. Cost 1.01 us against 1.38.
