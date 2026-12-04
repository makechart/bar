# Change Logs

## v0.1.0

 - add appearance options. the defaults keep the current look ( existing snapshots unchanged ):
   - `bar.radius` ( px, default 0 ): rounded bar ends. only the end away from the baseline is rounded, and a stacked bar
     rounds only the end of the whole stack ( the outermost non-zero segment; the segment below fills its lower corners ).
     kept within half the bar thickness, so a large value gives fully round ends. the bar layer is clipped at the baseline
     while on
   - `bar.max-width` ( px, default 0 = no limit ): largest bar thickness, bars centered in their slot
   - `bar.inner-gap` ( px, default 0 ): space between the bars in a group ( group mode )
   - `bar.opacity` ( 0 ~ 1, default 1 ): fill opacity
   - `bar.stroke` ( color, default auto = the bar's color ) / `bar.stroke-width` ( px, default 0 = none ): bar outlines
   - `label.show` ( default false ): values written on the bars, with `label.position` ( auto / inside / center / outside,
     default auto ), `label.format` ( default empty: 3 significant digits, k / M from a thousand up ), `label.size`
     ( px, default 11 ), `label.color` ( default auto: black or white by the bar color, text color outside the bars ).
     - auto: center when stacked ( 2+ visible series ), outside otherwise
     - stacked + outside: one label per stack with the total at its end ( with percent, labels go in the middle instead )
     - percent: labels show the share ( `.0%` ), the raw value stays in the tooltip
     - a label that doesn't fit its bar moves outside when it can ( single / grouped bars, or the outermost segment of a
       stack ), otherwise it's hidden; outside labels get room at the end of the value axis
 - add `styles`: style presets for quick style picking, each `{id, name: {en, zh-TW}, config}` with only what differs from
   the defaults ( no palette / background ). styles are about looks only: they never set `type`, `multiple`, `percent`,
   `bin`, `sort`, `brush` or `dancing`, so they work on every built-in bar chart ( column, bar, grouped, stacked, 100%,
   histogram ), and only change both axes together since x / y swap roles with `type`:
   - `default`: the defaults
   - `rounded`: rounded ends ( 8px ), wider gaps, no tick marks
   - `labeled`: value labels on the bars, slightly rounded, no tick marks
   - `slim`: thin bars ( max 8px ) with round ends, no axis lines or tick marks
   - `minimal`: bars side by side with no gap, no axis lines / tick marks / axis titles, legend at the bottom
   - `outline`: pale fill with an outline in the bar color
 - add test cases `style-<id>`, styles on bar / group / percent / histogram ( `style-<id>,<structure>` ), and
   `radius:*`, `bar:*`, `label:*` for the new options


## v0.0.20

 - fix bug: series colors depended on how many times the chart was drawn ( the legend, drawn in reverse order, took colors first, and setting the palette reset that only on the first draw ), so the editor and the shared page could color the series differently. colors are now assigned in series ( data column ) order: the first column always gets the first color. snapshots updated


## v0.0.19

 - specify the `@makechart/base` version in `extend` ( `^0.2.2` ), instead of always loading the latest base ( main )


## v0.0.18

 - hover a bar: if its label on the category axis was hidden for lack of room, show it until the pointer leaves
   ( `axis.peek`, needs @plotdb/chart >= 3.18.0; does nothing with older versions )
 - with @plotdb/chart >= 3.18.0 the category axis shows every label whenever a bar is at least ~1.2 lines tall
   ( it used to keep 1.5em between stacked labels, so 12px names on 21px bars showed every 2nd one ). test cases
   `label:people` and `label:peek`


## v0.0.17

 - legend at the bottom: the y axis column fits its labels ( `fit-content` as with the legend on the right ). it was a fixed
   2em, so long labels ran over the bars and the axis line moved into the plot
 - add test cases `legend:bottom,longname,type=column|bar` ( the y axis doesn't overlap the plot )


## v0.0.16

 - declare `tabinfo`, the section descriptions ( needs `@plotdb/chart` >= 3.17.0 ): the axis / legend / bin
   presets via `chart.utils.config.tab`, plus `sort` and `brush`
 - add a `tabinfo` test case: every path must name a section in `mod.config`


## v0.0.15

 - add `desc` ( en / zh-TW ) to the config items, shown under the label in the makechart style panel

## v0.0.14

 - declare `interactions` ( needs `@plotdb/chart` >= 3.16.0 ): only the brush filters ( `name`, or `value` in
   bin mode ). clicking a bar switches the dancing alignment, it does not filter
 - add `interactions:*` test cases
 - update the 7 `dash:*` snapshots for the new `@plotdb/dash` panel markup ( `ld-scope`, `ld=panel`, hint ).
   no change to bar itself

## v0.0.13

 - fix bug: with both `dancing` and `brush` on ( the defaults ), clicking the plot to clear a brush selection
   also switched the dancing alignment. a click that starts on the brush while it has a selection now only
   clears the selection
 - keep the dancing alignment across `parse` ( e.g. `set-raw` when another chart in a dashboard filters ).
   it is reset only when the series change
 - add `dancing:*` test cases


## v0.0.12

 - implement the `space` scope ( `mod.space` ), so `common.annotation.reference` draws reference lines
   ( needs `@plotdb/chart` >= 3.11.0; older versions never call it ). value axis maps the number,
   category axis takes a category name ( center of its band ), and in bin mode a number is placed inside
   its bin proportionally ( reversed for horizontal bars ). values outside the plot return null and are skipped.
 - add `ref:*` test cases


## v0.0.11

 - mark the `value` dimension `passive`, so editors' auto-binding leaves it alone ( a frequency table would
   otherwise get a column bound to `value` and fall into bin mode ). bind it by hand for raw data.
 - in bin mode, `size` bound to the same field as `value` is ignored and rows are counted
   ( needs `@plotdb/chart` >= 3.10.1 )
 - add test cases: `bin:size-same-as-value`, `dash:hist-*` ( histogram on raw rows crossfiltering a bar )


## v0.0.10

 - histogram from raw values: new `value` dimension and `bin` config ( `chart.utils.config.preset.bin` ).
   when `bin.enabled` and `value` is bound, values are grouped into bins by `chart.utils.bin`
   ( needs `@plotdb/chart` >= 3.10.0 ): `name` becomes the bin label, `size` is summed per bin
   when bound, otherwise rows are counted. subset rows are binned with the same edges.
 - in bin mode the brush emits a range filter on `value` ( `{type: 'range', value: [x0, x1], closed}` )
   instead of bin labels, and an external range filter moves the brush to the overlapping bins.
 - in bin mode sorting is ignored ( bins keep their numeric order ).
 - reset tint in `parse`, so colors used by the sample data don't push real series onto interpolated
   colors ( same as pie / percent-list )
 - add `bin:*` test cases


## v0.0.9

 - extend the lite base ( `@makechart/base` `lite/index.html`, no d3 ): needs `@makechart/base` >= 0.2.0
   and `@plotdb/chart` >= 3.7.0. scales / shapes / transitions use `chart.utils`, and transitions run on
   `chart.anim`, so animation can be recorded frame by frame ( `anim.manual` / `step` )
 - brush uses `chart.utils.brush`
 - add test cases ( `test/index.ls`, run with `npm test` via `@makechart/viewer` )


## v0.0.8

 - support subset presentation: `partial` draws a second layer inside each bar showing how
   much of it is selected, filled with the grey of the bar's own color rather than another
   palette entry
 - sync selection back from a filter: `mod.filter` moves the brush to the incoming range.
   it leaves the brush alone when the current box already covers the same bands, so a host
   that re-applies the selection on every render no longer snaps the box the user just dragged
 - dim legend items instead of removing them when `cfg.legend.subset.mode` is `dim`
 - fix bug: `mod.filter` moved the brush on `g.view` instead of `g.brush`, throwing
   `Cannot read properties of undefined ( reading 'extent' )`
 - fix bug: the far edge of a re-applied range landed exactly on a band boundary, where
   `Math.floor` counts it into the next band — the selection grew by one bar per round trip
 - fix bug: tip never appeared while brush was enabled. the brush overlay covers the plot
   area and takes every hover, so the accessor only ever saw the overlay; it now hit-tests
   with `elementsFromPoint` to find the bar under the pointer


## v0.0.7

 - separate percent calculation from raw in tooltip and validate value before using


## v0.0.6

 - use value-alt instead of construct tooltip string manually


## v0.0.5

 - fix bug: value in tooltip under percent mode shows 0
 - add percent number in tooltip if percent mode is on


## v0.0.4

 - use separated field `name` and `group` for tip rendering


## v0.0.3

 - use xaxis / yaxis format (chosen based on type) for tip formatting


## v0.0.2

 - fix bug: brush isn't hidden even if disabled
 - improve sample data
 - correctly support auto-select feature
 - fix bug: sort direction incorrect in bar mode


## v0.0.1

init release
