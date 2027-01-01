Feature: xinventory

  Scenario: collect_section_counts counts an inventory and writes nothing
    Given a trader with a stocked shelf, and AlifePlus with its Development world trace on
    When the player opens trade with the trader
    Then alifeplus_world.log shows one inv_dump(trade) line with the trader's id, item count and per-section counts, the same line the old xlibs log_inventory wrote
    And with the world trace off no inv_dump line is written
    And xinventory.script holds no format string and no log call
    Fail: a missing line, a changed line form, counts that do not sum to n, an inv_dump line with the trace off, or a log call in xinventory
    Result: 2027-01-01 PASS on anomaly-pc through testzone-send, trader 19475 in Cordon opened by run_talk_dialog and start_trade.
      Trace on: the trade line is identical to the one captured before the change, n=349 with counts summing to 349. Trace off: 0 lines.
      The market and service lines written through the same AlifePlus helper sum to their n. No Lua error in xray_damian.log.
