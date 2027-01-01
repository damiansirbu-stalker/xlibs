Feature: xsmart_spawn

  Scenario: get_tiered_squads caps a faction pool with the caller's ceiling
    Given an AlifePlus conquest held on a smart of a danger-tier-0 map
    When the smart's rows are written, at the conquest, at the next 60 s scan, and again after a save load
    Then the conquest and guard rows hold only the novice squad section, and a tier-1 map holds novice and advanced
    And a call with no ceiling returns the full pool with no danger-tier lookup
    Fail: a tier-0 row holding an advanced or veteran section, a tier whose pool differs from before, or a capped pool without a ceiling
    Result: 2027-01-01 PASS on anomaly-pc through testzone-send.
      esc_smart_terrain_5_4 conquered for loners: ap_conquest and ap_guard [stalker_sim_squad_novice] before the change, after it, the guard row rewritten by the scan, and after a save load.
      gar_smart_terrain_5_4 (tier 1): [duty_sim_squad_novice, duty_sim_squad_advanced]. No ceiling: 3 sections. The AlifePlus table equals the old xlibs one.
