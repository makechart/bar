module.exports =
  pkg:
    name: 'bar', version: '0.0.1'
    # lite: 不帶 d3 的 base. 補間改用 chart.anim, 可以逐格錄影 ( 見 @plotdb/chart utils/anim )
    extend: {name: "@makechart/base", version: "^0.2.2", path: "lite/index.html"}
    dependencies: []
    i18n:
      "zh-TW":
        "size": "長度"
        "value": "數值 ( 分組 )"
        "count": "筆數"
  init: ({root, context, t, pubsub}) ->
    pubsub.fire \init, mod: mod({context, t})

# 刷選框自己的節點 ( __data__.type ). hover 打到這些就往下找真正的 bar
brush-parts = <[overlay selection w e n s]>

# 資料值 -> 繪圖區座標 ( @plotdb/chart 的 space scope, 參考線用 ). 以圖表為 this 呼叫.
#  - 數值軸 ( linear ): 直接換
#  - 類別軸 ( band ): 給類別名稱就取那一格的中間
#  - 分組模式的類別軸: 給數值, 找出落在哪一組再在組內依比例內插 - 平均值、及格線才會畫在對的位置.
#    band 的 range 反過來 ( 橫條: 第一組在最下面 ) 時組內也要反過來
# bin 由呼叫端給 ( chart.utils.bin ) - 這裡在 mod 外面, 拿不到 context 裡的 chart
space-of = (bin, dir, v) ->
  if !(s = (@scale or {})[dir]) => return null
  if !s.bandwidth =>
    return if !(v?) or v == '' or isNaN(+v) => null else s(+v)
  bw = s.bandwidth!
  r = s.range!
  if !@binned =>
    p = s(v)
    return if !(p?) or isNaN(p) => null else p + bw / 2
  if !(v?) or v == '' or isNaN(v = +v) => return null
  info = @binned.info
  if (i = bin.index v, info) < 0 => return null
  # empty = false 時空的組不在畫面上, 落在那裡就沒有位置
  if !(d = @data.find (d) -> d.bin.index == i) => return null
  f = (v - info.edges[i]) / (info.edges[i + 1] - info.edges[i])
  s(d.name) + bw * (if r.0 > r[r.length - 1] => 1 - f else f)

# ---- 數值標籤 ( label ) 共用的小工具
svgns = "http://www.w3.org/2000/svg"
# 標籤與長條末端 ( 或長條邊緣 ) 的距離 ( px )
label-pad = 4
# 標籤擺法: inside / center / outside, 或 total ( 堆疊時在整根末端標總和 ).
#  - auto: 堆疊 ( 兩段以上 ) 時寫在每段中間, 其他寫在末端外側
#  - 堆疊時每一段的外側就是下一段, 所以 outside 改成整根的總和; percent 的總和都是 100%, 改寫在每段中間
label-mode = (cfg, nvis) ->
  pos = (cfg.label or {}).position or \auto
  stacked = cfg.multiple == \stack and nvis > 1
  if pos == \auto => pos = if stacked => \center else \outside
  if stacked and pos == \outside => pos = if cfg.percent => \center else \total
  pos
# 顏色的亮度 ( 0 ~ 1 ), 給標籤挑黑字或白字. 認不得的回傳 null
luma = (c) ->
  c = "#{c or ''}".trim!
  if m = /^#([0-9a-f]{3})$/i.exec c => v = m.1.split('').map -> parseInt(it + it, 16)
  else if m = /^#([0-9a-f]{6})/i.exec c => v = [0 1 2].map (i) -> parseInt m.1.substr(i * 2, 2), 16
  else if m = /^rgba?\(([^)]+)\)/i.exec c => v = m.1.split(/[\s,\/]+/).filter(-> it).map -> parseFloat it
  else return null
  if v.length < 3 or v.slice(0, 3).some(-> isNaN it) => return null
  (0.299 * v.0 + 0.587 * v.1 + 0.114 * v.2) / 255
# 圓角時繪圖區的 clipPath ( 長條的起點那一端往基線外延伸, 再裁掉 ). 同一頁可能有好幾張圖, id 要不同
clip-count = 0

mod = ({context, t}) ->
  {chart} = context
  {scale: Scale, brush: Brush, format, debounce, anim: {join}} = chart.utils
  # 標籤的數值格式. percent 時標的是比例 ( 0 ~ 1 )
  # 沒設格式時: 三位有效數字, 千以上用 k / M ( .3~s 的 0.4 會寫成 400m, 標籤上不好讀 )
  label-format = (cfg) ->
    if (f = (cfg.label or {}).format) => return (try format.from(f) catch e => format.from('.3~s'))
    if cfg.percent => return format.from '.0%'
    [big, small] = [format.from('.3~s'), format.from(',.3~r')]
    (v) -> if Math.abs(v) >= 1000 => big(v) else small(v)
  # 以下幾個以圖表為 this 呼叫 ( .call @ ). chart 只轉接 mod 認得的方法, 自訂的不能掛在 mod 上
  # 一串文字在 size px 時的寬度. 暫時放一個 text 進繪圖區量, 量完拿掉 ( 不留在畫面上 )
  text-width = (texts, size) ->
    if !texts.length => return []
    n = document.createElementNS svgns, \text
    n.setAttribute \font-size, "#{size}px"
    n.setAttribute \visibility, \hidden
    @g.view.appendChild n
    ret = texts.map (t) ->
      n.textContent = t
      try n.getComputedTextLength! catch e => (t.length * size * 0.6)
    @g.view.removeChild n
    ret

  # 圓角時把長條那一層裁到基線為止 ( 長條起點那一端會往基線外多畫一點, 見 render 的 shape ).
  # 沒有圓角就整個拿掉, 畫面跟以前完全一樣
  clip = (enabled) ->
    if !enabled =>
      if @_clip-node =>
        if @_clip-node.parentNode => @_clip-node.parentNode.removeChild @_clip-node
        @_clip-node = null
        @g.subview.removeAttribute \clip-path
      return
    if !@_clip-node =>
      @_clip-node = document.createElementNS svgns, \clipPath
      @_clip-node.setAttribute \id, (id = "mc-bar-clip-#{++clip-count}")
      @_clip-node.appendChild document.createElementNS(svgns, \rect)
      @g.view.insertBefore @_clip-node, @g.subview
      @g.subview.setAttribute \clip-path, "url(##id)"
    big = 100000
    r = @_clip-node.firstChild
    [x, y, w, h] = if @type == \column => [-big, -big, 2 * big, big + @scale.y(0)]
    else [@scale.x(0), -big, big, 2 * big]
    for k, v of {x, y, width: w, height: h} => r.setAttribute k, v

  # 數值標籤: 量字寬, 依擺法決定位置; 放不下的改放外側 ( 能的話 ) 或不顯示.
  # cands 由 render 給: 每一段 ( kind seg ) 或堆疊的總和 ( kind total ), 帶著長條的最終位置
  labels = (cands = []) ->
    lc = @cfg.label or {}
    if !lc.show =>
      if @g.label =>
        Array.from(@g.label.childNodes).map ~> @anim.interrupt it
        if @g.label.parentNode => @g.label.parentNode.removeChild @g.label
        @g.label = null
      return
    if !@g.label =>
      @g.label = document.createElementNS svgns, \g
      @g.label.setAttribute \class, \labels
      @g.label.setAttribute \pointer-events, \none
      @g.view.insertBefore @g.label, @g.brush
    size = +lc.size or 11
    col = @type == \column
    box = @layout.get-box \view
    [pv, ps, cv, cs] = if col => <[y height x width]> else <[x width y height]>
    # 值軸方向的範圍. column 往上長 ( 座標變小 ), bar 往右長
    lim = if col => box.height else box.width
    dir = if col => -1 else 1
    bw = if col => @scale.x.bandwidth! else @scale.y.bandwidth!
    group = @cfg.multiple == \group
    inner-gap = +(@cfg.bar or {}).inner-gap or 0
    mode = label-mode @cfg, @series.filter((s, i) ~> @legend.is-visible i).length
    widths = text-width.call @, cands.map(-> it.text), size
    # 長條在值軸上的起點與末端
    ends = (a) -> if col => [a[pv] + a[ps], a[pv]] else [a[pv], a[pv] + a[ps]]
    items = []
    cands.map (c, i) ~>
      w = widths[i]
      [ext, across] = if col => [size, w] else [w, size]
      a = c.a0
      [st, en] = ends a
      if c.kind == \total => en = ends(c.a1).1
      fit-in = Math.abs(en - st) >= ext + 2 * label-pad and across <= a[cs] - 1
      out = en + dir * (label-pad + ext / 2)
      # 外側: 不能超出繪圖區; 分組時不能跨到隔壁那根的位置
      room = if group and c.kind == \seg => a[cs] + inner-gap else bw - 2
      fit-out = out - ext / 2 >= 0 and out + ext / 2 <= lim and across <= room
      place = if c.kind == \total => (if fit-out => \outside else null)
      else if mode == \outside => (if fit-out => \outside else if fit-in => \inside else null)
      else if fit-in => mode
      else if c.outer and fit-out => \outside
      else null
      if !place => return
      along = if place == \inside => en - dir * (label-pad + ext / 2)
      else if place == \center => (st + en) / 2
      else out
      cross = c.cat + a[cv] + a[cs] / 2
      color = if lc.color and lc.color != \auto => lc.color
      # 長條外, 或長條的填色很淡 ( 線稿 ): 用文字顏色
      else if place == \outside or (c.bar-opacity ? 1) < 0.5 => \currentColor
      else if (l = luma c.fill)? and l > 0.6 => \#222
      else \#fff
      [x, y] = if col => [cross, along] else [along, cross]
      items.push {key: c.key, text: c.text, x, y, color, opacity: c.opacity}
    tj = join root: @g.label, tag: \text, cls: \label, data: items, key: (d) -> d.key
    tj.exit.map (n) ~>
      @anim.interrupt n
      if n.parentNode => n.parentNode.removeChild n
    # 新的標籤直接出現在終點 ( 淡入 ), 不跟著長條從基線飛上來
    tj.enter.map (n) ->
      d = n.__data__
      n.setAttribute \text-anchor, \middle
      n.setAttribute \dominant-baseline, \central
      n.setAttribute \x, d.x
      n.setAttribute \y, d.y
      n.setAttribute \opacity, 0
    tj.nodes.map (n) ~>
      d = n.__data__
      n.textContent = d.text
      n.setAttribute \font-size, "#{size}px"
      n.setAttribute \fill, d.color
      @anim.tween n, {x: d.x, y: d.y, opacity: d.opacity}

  sample: ->
    cat = <[apple banana peach orange]>
    raw: [0 to 10].map (val) ~>
      ret = {name: "Y#{1995 + val}"}
      for i from 0 to 3 => ret[cat[i]] = (10 * Math.random!).toFixed(1)
      return ret
    binding:
      size: [0 to 3].map (i) -> {key: cat[i], unit: "KG"}
      name: {key: "name"}
  # 樣式預設集: 編輯器套用時先重設為預設值、再合併 config ( palette 與 background 保留 ),
  # 所以 config 只寫跟預設不同的部分, 不寫配色.
  # 樣式只管外觀, 結構交給內建圖表 ( 柱狀 / 長條 / 分組 / 堆疊 / 100% / 直方圖 ):
  # 不碰 type、multiple、percent、bin、sort、brush、dancing 這些改變資料意義或排列的設定,
  # 套到任何組合都不會壞. 軸也只動兩軸一起改才合理的部分 ( type 切換時 x / y 軸的角色會對調 )
  styles:
    * id: \default, name: {en: "Default", "zh-TW": "預設"}, config: {}
    # 圓角柔和: 外端圓角、間距加大, 拿掉刻度線
    * id: \rounded, name: {en: "Rounded", "zh-TW": "圓角柔和"}
      config:
        gap: 10
        bar: {radius: 8}
        xaxis: {tick: {inner: 0}}
        yaxis: {tick: {inner: 0}}
    # 數值標籤: 直接把數值寫在長條上 ( 單一系列 / 分組寫在末端外側, 堆疊寫在每一段中間 )
    * id: \labeled, name: {en: "Value labels", "zh-TW": "數值標籤"}
      config:
        gap: 4
        bar: {radius: 2}
        label: {show: true}
        xaxis: {tick: {inner: 0}}
        yaxis: {tick: {inner: 0}}
    # 細長: 長條限寬、膠囊狀端點, 留大量空白
    * id: \slim, name: {en: "Slim", "zh-TW": "細長"}
      config:
        gap: 2
        bar: {max-width: 8, inner-gap: 2, radius: 4}
        xaxis: {tick: {inner: 0}, baseline: {show: false}}
        yaxis: {tick: {inner: 0}, baseline: {show: false}}
    # 極簡: 沒有軸線、刻度與軸標題, 長條緊貼成色塊, 圖例放下方
    * id: \minimal, name: {en: "Minimal", "zh-TW": "極簡"}
      config:
        gap: 0
        xaxis: {baseline: {show: false}, tick: {inner: 0}, caption: {show: false}}
        yaxis: {baseline: {show: false}, tick: {inner: 0}, caption: {show: false}}
        legend: {position: \bottom}
    # 外框線稿: 淡淡的填色加上同色外框
    * id: \outline, name: {en: "Outline", "zh-TW": "外框線稿"}
      config:
        gap: 8
        bar: {opacity: 0.18, stroke-width: 1.5, radius: 2}
  config: {
    legend: {} <<< chart.utils.config.preset.legend
    xaxis: JSON.parse(JSON.stringify(chart.utils.config.preset.axis))
    yaxis: JSON.parse(JSON.stringify(chart.utils.config.preset.axis))
  } <<< chart.utils.config.preset.default <<<
    sort:
      enabled: type: \boolean, default: false, desc: {en: "sort the bars instead of keeping the data order ( ignored when bin is on )", "zh-TW": "把長條排序，而不是照資料原本的順序 ( 開啟 bin 分組時不作用 )"}
      dir: type: \choice, values: <[asc desc]>, default: \asc, desc: {en: "sort direction: asc puts the smallest first, desc the largest first", "zh-TW": "排序方向：asc 由小到大，desc 由大到小"}
      dimension: type: \choice, values: <[name size]>, default: \size, desc: {en: "what to sort by: name sorts by the category name, size by the total of the visible series", "zh-TW": "依什麼排序：name 依類別名稱，size 依目前顯示的系列加總"}
    type: type: \choice, values: <[bar column]>, default: \column, desc: {en: "bar draws horizontal bars, column draws vertical bars", "zh-TW": "bar 畫橫向長條，column 畫直向長條"}
    brush:
      enabled: type: \boolean, default: true, desc: {en: "drag across the chart to select a range of categories, to filter other charts on a dashboard", "zh-TW": "在圖上拖拉選取一段類別，用來篩選儀表板上的其他圖"}
    multiple: type: \choice, values: <[stack group]>, default: \stack, desc: {en: "how several series are drawn: stack piles them into one bar, group puts them side by side", "zh-TW": "多個系列怎麼畫：stack 疊成一根長條，group 並排"}
    percent: type: \boolean, default: false, desc: {en: "draw each series as a share of its bar's total, so stacked bars all reach 100%", "zh-TW": "以各系列佔該長條總和的比例來畫，堆疊的長條都會到 100%"}
    dancing: type: \boolean, default: true, desc: {en: "click the chart to line up the stacked bars on the next series in turn, so that series is easy to compare ( stack mode, not with percent )", "zh-TW": "點擊圖表時，依序改以下一個系列為基準對齊堆疊的長條，方便比較該系列 ( 用於 stack，開啟 percent 時不作用 )"}
    gap: type: \number, default: 2, min: 0, max: 100, step: 1, desc: {en: "space between bars ( px ); in group mode, the space between groups", "zh-TW": "長條之間的間距 ( px )；group 模式下是每組之間的間距"}
    # 長條本身的外觀. 預設值 = 一直以來的樣子 ( 直角、不限寬、沒有外框 )
    bar:
      radius: type: \number, default: 0, min: 0, max: 100, step: 0.5, desc: {en: "corner radius of the bar ends ( px ); only the end away from the baseline is rounded, and a stacked bar rounds only the end of the whole stack. kept within half the bar thickness, so a large value gives fully round ends", "zh-TW": "長條末端的圓角半徑 ( px )；只圓離基線較遠的那一端，堆疊時只圓整根的最外端。不會超過長條粗細的一半，所以設很大就是半圓的端點"}
      max-width: type: \number, default: 0, min: 0, max: 500, step: 1, desc: {en: "largest thickness of a bar ( px ); bars are centered in their slot. 0 for no limit", "zh-TW": "長條最粗多少 ( px )，變細的長條置中在原本的位置；0 表示不限制"}
      inner-gap: type: \number, default: 0, min: 0, max: 50, step: 0.5, desc: {en: "space between the bars in a group ( px, group mode )", "zh-TW": "同一組裡長條之間的間距 ( px，用於 group 模式 )"}
      opacity: type: \number, default: 1, min: 0, max: 1, step: 0.01, desc: {en: "opacity of the bar fill ( 0 to 1 ); with an outline, a low value gives a line-art look", "zh-TW": "長條填色的不透明度 ( 0 到 1 )；搭配外框、設低一點就是線稿的樣子"}
      stroke:
        type: \color, default: \auto, presets: <[auto]>
        desc: {en: "color of the bar outlines; auto uses the bar's own color", "zh-TW": "長條外框的顏色；auto 使用長條本身的顏色"}
        i18n: en: {"auto": "Auto"}, "zh-TW": {"auto": "自動"}
      stroke-width: type: \number, default: 0, min: 0, max: 20, step: 0.5, desc: {en: "thickness of the bar outlines ( px ); 0 draws none", "zh-TW": "長條外框的粗細 ( px )；0 表示不畫外框"}
    # 數值標籤. 放不下的會改放到外側 ( 單一長條或堆疊最外段 ), 再放不下就不顯示
    label:
      show: type: \boolean, default: false, desc: {en: "write the values on the bars", "zh-TW": "把數值寫在長條上"}
      position: type: \choice, values: <[auto inside center outside]>, default: \auto, desc: {en: "where the labels go: inside near the end of the bar, center in the middle, outside past the end. stacked bars with outside get one label with the total at the end of the stack ( with percent, labels go in the middle instead ). auto: center when stacked, outside otherwise. a label that doesn't fit moves outside if it can, or is hidden", "zh-TW": "標籤的位置：inside 在長條內靠末端，center 在中間，outside 在末端外側。堆疊時選 outside 是在整根末端標總和 ( 開啟 percent 時改標在每段中間 )。auto：堆疊時 center，其他 outside。放不下的標籤能移到外側就移，不行就不顯示"}
      format: type: \format, default: '', desc: {en: "number format of the labels, e.g. .3s or ,.1f ( d3-format ); with percent the labels are shares ( 0 to 1 ), e.g. .1%. empty: 3 significant digits ( k, M from a thousand up ), or .0% with percent", "zh-TW": "標籤的數值格式，例如 .3s 或 ,.1f ( d3-format )；開啟 percent 時標籤是比例 ( 0 到 1 )，例如 .1%。空白時取三位有效數字 ( 千以上用 k、M )，開啟 percent 時用 .0%"}
      size: type: \number, default: 11, min: 6, max: 48, step: 0.5, desc: {en: "font size of the labels ( px )", "zh-TW": "標籤的字級 ( px )"}
      color:
        type: \color, default: \auto, presets: <[auto]>
        desc: {en: "color of the labels; auto picks black or white to contrast with the bar, and the text color outside the bars", "zh-TW": "標籤的顏色；auto 在長條上依底色自動選黑或白，長條外用文字顏色"}
        i18n: en: {"auto": "Auto"}, "zh-TW": {"auto": "自動"}
    # 打開而且有綁 value 時才有作用: 原始數值分組成區間 ( 直方圖 ), 見 @plotdb/chart utils/bin
    bin: JSON.parse(JSON.stringify(chart.utils.config.preset.bin))
  # 段落 ( tab ) 的說明, key 是段落的路徑. preset 的段落由 chart.utils.config.tabinfo 掛上來, 共用的 common 由核心補
  tabinfo: chart.utils.config.tabinfo({xaxis: \axis, yaxis: \axis, legend: \legend, bin: \bin}) <<<
    sort: desc: {en: "sort the bars by name or by size, instead of keeping the data order", "zh-TW": "依名稱或大小排序長條，而不是照資料原本的順序"}
    brush: desc: {en: "drag across the chart to select a range of bars, which filters other charts on a dashboard", "zh-TW": "在圖上拖曳選取一段長條，並篩選儀表板上的其他圖"}
    bar: desc: {en: "look of the bars: rounded ends, largest thickness, space within a group, fill opacity and outline", "zh-TW": "長條的外觀：末端圓角、最大粗細、組內間距、填色透明度與外框"}
    label: desc: {en: "values written on the bars: position, format, size and color", "zh-TW": "寫在長條上的數值：位置、格式、字級與顏色"}
  dimension:
    size: {type: \R, multiple: true, name: "size"}
    name: {type: \NCO, name: "name"}
    # 原始數值. bin.enabled 時依 bin 設定分組: name 變成區間, size 有綁是各組加總, 沒綁是筆數.
    # passive: 編輯器自動綁定時跳過 - 不然次數分配表會被補一個欄位上來, 誤進分組模式
    value: {type: \R, name: "value", passive: true}
  init: ->
    @tint = tint = new chart.utils.tint!
    # brush 有選取時, 在繪圖區點一下是清掉選取 ( brush 的手勢 ), 不是要換 dancing 的對齊.
    # brush 只會吞掉拖曳後的 click, 這種沒拖的點擊要自己判斷: 按下時就記住當時有沒有選取
    @svg.addEventListener \pointerdown, (e) ~>
      @_clear-brush = (((e.target or {}).__data__ or {}).type in brush-parts) and !!(@brush and @brush.selection!)
    , true
    @svg.addEventListener \click, (e) ~>
      if @_clear-brush => return @_clear-brush = false
      n = e.target
      while n != @svg
        if !n => return
        if !(n.classList and n.classList.contains(\pdl-cell)) =>
          n = n.parentNode
          continue
        if n.getAttribute(\data-name) == \view => break else return
      if !@cfg.dancing or @cfg.percent => return
      idx = @align-idx or 0
      while true
        @align-idx = ((@align-idx or 0) + 1) % (@series.length + 1)
        if @legend.is-visible(@align-idx) or @align-idx == idx => break
      @resize!
      @render!
    @g = Object.fromEntries <[view xaxis yaxis legend]>.map ~> [it, @layout.get-group it]
    @g.subview = @g.view.appendChild document.createElementNS(svgns, \g)
    @g.brush = @g.view.appendChild document.createElementNS(svgns, \g)
    @brushs = x: new Brush(dir: \x), y: new Brush(dir: \y)
    @brush-type = ~> if @cfg.type == \bar => \y else \x
    @range = "null"
    brush = debounce 150, (e) ~>
      if !@cfg.brush.enabled => return
      range = e.selection
      if (_range = JSON.stringify(range)) == @range => return else @range = _range
      if !range => return @filter (if @binned => {value: undefined} else {name: undefined}), true
      domain = @scale[@brush-type!]domain!
      bandwidth = @scale[@brush-type!]bandwidth!
      if @brush-type! == \x =>
        range = range.map -> Math.floor(it / bandwidth) >? 0 <? (domain.length - 1)
      else
        box = @layout.get-box \view
        range = range.map -> Math.floor((box.height - it) / bandwidth) >? 0 <? (domain.length - 1)
        range = [range.1, range.0]
      # 分組模式: 對原始數值發區間 ( host 拿原始列篩 ), 不是區間標籤
      if @binned =>
        [a, b] = range.map ~> @data[it].bin.index
        return @filter {value: chart.utils.bin.filter(a, b, @binned.info)}, true
      @filter {name: {type: 'index', value: [range.0 to range.1].map -> domain[it]}}, true
    @brushs.x.on \end, (e) ~> if @brush-type! == \x => brush e
    @brushs.x.on \brush, (e) ~> if @brush-type! == \x => brush e
    @brushs.y.on \end, (e) ~> if @brush-type! == \y => brush e
    @brushs.y.on \brush, (e) ~> if @brush-type! == \y => brush e
    @scale = scale = {}
    @yaxis = new chart.utils.axis layout: @layout, name: \yaxis, direction: \left
    @xaxis = new chart.utils.axis layout: @layout, name: \xaxis, direction: \bottom
    @legend = new chart.utils.legend do
      layout: @layout
      name: \legend
      root: @root
      shape: (d) -> @setAttribute \fill, tint.get(d.text or d.key)
    @legend.on \select, ~> @bind!; @resize!; @render!
    # d3.brush covers the whole svg element. need to support by calculation. TODO
    # for now we simply hide brush group if brush is not enabled
    # 類別軸的標籤放不下時會被抽稀. 滑鼠移到某一根 bar 上, 就把它那一格的標籤暫時亮出來
    # ( axis.peek, @plotdb/chart >= 3.18.0; 舊版沒有就不做 )
    peek = (name) ~>
      a = if @type == \column => @xaxis else @yaxis
      if a and a.peek => a.peek name
    @svg.addEventListener \pointerleave, -> peek null
    @tip = new chart.utils.tip {
      root: @root
      accessor: ({evt}) ~>
        ret = tip-of evt
        # bar 的 group 才是類別軸上的那一格 ( name 是系列名稱 )
        peek(if ret => ret.group else null)
        ret
      range: ~> @layout.get-node \view .getBoundingClientRect!
    }
    tip-of = (evt) ~>
        if !(evt.target and data = evt.target.__data__) => return null
        # brush 蓋在整個繪圖區上, 開著的時候 hover 全部打在它身上, tip 就再也出不來.
        # 拿座標往下找真正被指到的那一根 - elementsFromPoint 回傳的是整疊命中的元素,
        # brush 自己的幾片在最上面, 底下才是 bar
        if data.type in brush-parts and evt.client-x? =>
          data = null
          for n in document.elements-from-point(evt.client-x, evt.client-y)
            d = n.__data__
            if !d or (d.type in brush-parts) => continue
            if !(d.raw?) => continue
            data = d
            break
        if !data => return null
        if data.type in brush-parts => return
        p = if !@cfg.percent => ""
        else if isNaN(data.percent) => "(-%)"
        else "(#{(data.percent * 100).toFixed(1)}%)"
        v = if isNaN(data.raw) => '-'
        else
          fmt = @cfg?[if @type == \column => \yaxis else \xaxis]?label?format or '.2s'
          "#{format.from(fmt)(data.raw)}#{data.unit or ''}"
        return {name: data.name or '', group: data.group or '', value: v, value-alt: p}
    /* # this is a PoC of updating brush automatically
    setInterval (~>
      if @cfg.type == \column =>
        if !@scale?x => return
        w = @scale.x.bandwidth!
        range = @scale.x.range!
        @_x = (@_x or range.0)
        @brushs.x.move [@_x + w * 0.1, @_x + w * 0.8]
        @_x = @_x + w
        if @_x + w > range.1 => @_x = 0
    ), 1000 */

  destroy: -> if @tip => @tip.destroy!

  filter-dims: -> if @binned => <[value]> else <[name]>
  # 只有 brush 會發 filter. 點柱子是換對齊 ( dancing ), 點圖例只是顯示 / 隱藏 series
  interactions: -> if @cfg.brush.enabled => {brush: @filter-dims!} else {}

  space:
    x: (v) -> space-of.call @, chart.utils.bin, \x, v
    y: (v) -> space-of.call @, chart.utils.bin, \y, v

  filter: (filters, internal = false) ->
    @render!
    # internal = 這個 filter 就是 brush 自己發出來的, 不必再回頭動 brush
    if internal => return
    if !@brush or !@brush.attached! => return
    scale = @scale[@brush-type!]
    if !scale or !scale.domain => return
    domain = scale.domain!
    if @binned =>
      if !(\value of (filters or {})) => return
      # 外面給的 range 換成重疊到的組, 再換成畫面上的位置 ( 空的組可能被拿掉, 所以要查 )
      sel = chart.utils.bin.select (filters or {}).value, @binned.info
      idx = if !sel => [] else @data.map((d, i) -> if d.bin.index >= sel.0 and d.bin.index <= sel.1 => i else -1).filter -> it >= 0
    else
      f = (filters or {}).name
      # 舊寫法: 直接給 brush 的像素區間
      if Array.isArray f => return @brush.move f.map ~> @scale[@brush-type!](it)
      vs = (f or {}).value or []
      idx = (vs.map -> domain.indexOf it).filter -> it >= 0
    if !idx.length => return @brush.move null
    [a, b] = [Math.min.apply(Math, idx), Math.max.apply(Math, idx)]
    bw = scale.bandwidth!
    # 目前這個框已經框到同一批 band 就不要動它. host 每次 render 都會把選取灌回來,
    # 不擋的話使用者放開滑鼠就會看到框跳去對齊格線 - 選的東西沒變, 只是框自己動了
    if (cur = @brush.selection!) =>
      ci = if @brush-type! == \x => cur.map ~> Math.floor(it / bw) >? 0 <? (domain.length - 1)
      else
        box = @layout.get-box \view
        cur.map ~> Math.floor((box.height - it) / bw) >? 0 <? (domain.length - 1)
      if (Math.min.apply(Math, ci) == a and Math.max.apply(Math, ci) == b) => return
    # brush 只認得連續區間, 所以外面灌進來的值列表取頭尾.
    # 遠端那一側退 1px: 剛好落在格線上會被 Math.floor 算進下一格, 灌回去的選取
    # 就會每同步一次多吃一根 ( 來回幾次整排都被選中 )
    if @brush-type! == \x => @brush.move [a * bw, (b + 1) * bw - 1]
    else
      box = @layout.get-box \view
      @brush.move [box.height - (b + 1) * bw + 1, box.height - a * bw]
  parse: ->
    # 配色是依「第幾個遇到的 key」分配的, 不重置的話範例資料用掉的色號會留著,
    # 真實資料只好拿內插出來的顏色 - pie 與 percent-list 本來就有這一行
    @tint.reset!
    # 分組模式: data 整個換成各組 ( 核心已經掛好的 subset 不能用, bin.parse 會用同一組區間重算 )
    @binned = if (@cfg.bin or {}).enabled and @binding.value => chart.utils.bin.parse.call @, {config: @cfg.bin} else null
    if @binned => @data = @binned.data
    # 長條的 series. 分組模式沒綁 size 時只有一條「筆數」
    sb = @binding.size
    @series = if sb and !Array.isArray(sb) => [sb] else (sb or [])
    # 跟 value 同一欄的 size 在分組時不算 ( bin.parse 也略過了 ), 只留它用到的那幾欄
    if @binned => @series = @binned.keep.map ~> @series[it]
    if @binned and !@series.length => @series = [{key: \count, name: t(\count)}]
    @data.map (d) -> d.size = d.size.map -> if isNaN(it) => 0 else it
    # dancing 的對齊是使用者點出來的, 只有 series 換了才重設. 儀表板裡別的圖一篩選就會重新 set-raw, 不能每次都清掉
    sig = JSON.stringify @series.map -> it.key
    if sig != @_series-sig => @align-idx = undefined
    @_series-sig = sig
  resize: ->
    @root.querySelector('.pdl-layout').classList.toggle \legend-bottom, @cfg.legend.position == \bottom
    @type = @cfg.type or \column
    @brush = @brushs[@brush-type!]
    @legend.config @cfg.legend
    # 配色依系列 ( 資料欄位 ) 順序先分好: 圖例是反過來畫的, 讓它先拿色的話, 顏色會跟著畫了幾次而變
    # ( 換 palette 時 tint.set 會 reset, 只畫一次的分享頁與重畫多次的編輯器就不一樣 )
    if @cfg.palette => @tint.set @cfg.palette
    @series.map (s) ~> @tint.get(s.name or s.key)
    # order reversed to make it visually aligned with bar.
    @legend.data [{
      key: i, text: @series[i].name or @series[i].key
    } for i from @series.length - 1 to 0 by -1 ]
    @layout.update false

    #@tip.toggle(if @cfg.{}tip.enabled? => @cfg.tip.enabled else true)

    @max-per-group = @series
      .filter (d,i) ~> @legend.is-visible(i)
      .map (d,i) ~> Math.max.apply(Math, @data.map -> it.size[i])

    # alternative align base. required for dancing stack
    if @cfg.align-idx and !@align-idx => @align-idx = @cfg.align-idx
    align-idx = (if @cfg.percent => 0 else (@align-idx or 0)) <? @series.length
    @base-offset = @data.map (d) ~> [0 til align-idx].reduce(
      ((a,b) ~> a + if !@legend.is-visible b => 0 else d.size[b]),0
    ) or [0]
    @delta = delta = Math.max.apply(Math, @base-offset)
    # stack bar
    if @cfg.multiple == \stack
      # 100% stack
      if @cfg.percent => max = 1
      else
        max = Math.max.apply(Math,
          @data.map (d) ~> [align-idx til d.size.length].reduce(
            ((a,b) ~> a + if !@legend.is-visible b => 0 else d.size[b]),0
          )
        ) + (delta or 0)
    # group bar
    else if @cfg.multiple == \group
      max = Math.max.apply(
        Math,
        @data.map (d) ~> Math.max.apply(Math, d.size.filter((v,i)~>@legend.is-visible(i)))
      )
    # split bars
    else if @cfg.multiple == \split
      max = @max-per-group.reduce(((a,b) -> a + b),0)
    @order = @data.map (d,i) -> {key: d._idx, idx: i, name: d.name}
    @data.map (d,i) ~> d.sum = d.size.filter((d,i) ~> @legend.is-visible(i)).reduce(((a,b) -> a + b),0)
    # 分組的順序就是數值的順序, 不排
    if @cfg.{}sort.enabled and !@binned =>
      @order.sort (a,b) ~>
        d = if @cfg.sort.dimension == \size => (@data[a.idx].sum - @data[b.idx].sum)
        else
          na = @data[a.idx].name
          nb = @data[b.idx].name
          na = if isNaN(+na) => na else +na
          nb = if isNaN(+nb) => nb else +nb
          if na > nb => 1 else if na < nb => -1 else 0
        (if @cfg.sort.dir == \asc xor @cfg.type == \bar => 1 else -1) * d
    if @cfg.palette => @tint.set @cfg.palette
    @layout.update false

    box = @layout.get-box \view

    if @type == \column =>
      @scale <<<
        y: Scale.linear!domain([0,max]).range [box.height, 0]
        x: Scale.band!domain @order.map(->it.name or it.key) .range [0, box.width]
      max-tick = Math.ceil(@layout.get-box \yaxis .height / 40) >? 2
      yticks = if @cfg.bump => [1 to ((@parsed.length or 1) >? 1)]
      else @scale.y.ticks((@cfg.{}yaxis.tick.count or 4) <? max-tick)
      @yaxis.config @cfg.yaxis
      v = @series.0 or {}
      if @series.length > 1 => @yaxis.caption( if v.unit => "#{v.unit}" else '')
      else @yaxis.caption( (v.name or v.key or '') + if v.unit => "(#{v.unit})" else '')
      @yaxis.ticks yticks
      @yaxis.scale @scale.y
      @xaxis.config @cfg.xaxis
      @xaxis.ticks @data.map -> it.name
      @xaxis.scale @scale.x
      @xaxis.caption(
        if (b = if @binned => @binding.value else @binding.name) =>
          (b.name or b.key or '') + (if b.unit => "(#{b.unit})" else '')
        else ''
      )
    else
      @scale <<<
        x: Scale.linear!domain([0,max]).range [box.width, 0]
        y: Scale.band!domain @order.map(->it.name or it.key) .range [0, box.height]
      max-tick = Math.ceil(@layout.get-box \xaxis .width / 80) >? 2
      xticks = if @cfg.bump => [1 to ((@parsed.length or 1) >? 1)]
      else @scale.x.ticks((@cfg.{}xaxis.tick.count or 4) <? max-tick)
      @xaxis.config @cfg.xaxis
      v = @series.0 or {}
      if @series.length > 1 => @xaxis.caption( if v.unit => "#{v.unit}" else '')
      else @xaxis.caption( (v.name or v.key or '') + if v.unit => "(#{v.unit})" else '')
      @xaxis.ticks xticks
      @xaxis.scale @scale.x
      @yaxis.config @cfg.yaxis
      @yaxis.ticks @data.map -> it.name
      @yaxis.scale @scale.y
      @yaxis.caption(
        if (b = if @binned => @binding.value else @binding.name) =>
          (b.name or b.key or '') + (if b.unit => "(#{b.unit})" else '')
        else ''
      )

    # 數值標籤寫在末端外側時, 數值軸的盡頭留出標籤的空間, 最長的那根才放得下.
    # percent 的堆疊每根都到 100%, 外側本來就放不下 ( 會改放內側 ), 不留
    @_headroom = 0
    lc = @cfg.label or {}
    if lc.show =>
      nvis = @series.filter((s, i) ~> @legend.is-visible i).length
      m = label-mode @cfg, nvis
      if m in <[outside total]> and !(@cfg.percent and @cfg.multiple == \stack) =>
        size = +lc.size or 11
        @_headroom = if @type == \column => size + label-pad + 1
        else
          fmt = label-format @cfg
          texts = []
          @data.map (d) ~>
            if m == \total => return texts.push fmt(d.sum)
            sum = if @cfg.percent => (d.size.filter((v, i) ~> @legend.is-visible i).reduce(((a, b) -> a + b), 0) >? 1) else 1
            d.size.map (v, i) ~> if @legend.is-visible(i) => texts.push fmt(if @cfg.percent => v / sum else v)
          (Math.max.apply(Math, [0] ++ text-width.call(@, texts, size))) + label-pad + 2

    # xaxis and yaxis affect each other and they all affect view.
    # we may need to update them until stable but for now we simply layout twice.
    for i from 0 til 2 =>
      @layout.update false
      box = @layout.get-box('view')
      [w,h] = [box.width, box.height]
      @tint.set @cfg.palette
      r = @cfg.dot-size or 3
      hr = @_headroom or 0
      @scale.x.range [0, w - r - (if @type == \bar => hr else 0)]
      @scale.y.range [h, r + (if @type == \column => hr else 0)]
      @xaxis.render!
      @yaxis.render!

    box = @layout.get-box \view
    if @brush-type! == \x => @brush.extent [[0, 1],[box.width, box.height - 2]]
    else @brush.extent [[1, 0],[box.width - 2, box.height]]

  render: ->
    {binding, series, scale, range, delta, base-offset, max-per-group, cfg, tint, data, type, legend, binned} = @
    self = @
    # 所有補間都走 chart 的時鐘 ( @anim ), manual 模式下可以逐格錄
    tween = (n, attrs, opt) ~> @anim.tween n, attrs, opt
    drop = (n) ~>
      @anim.interrupt n
      Array.from(n.querySelectorAll \rect).map ~> @anim.interrupt it
      if n.parentNode => n.parentNode.removeChild n
    partial = (@subset.mode! == \partial)
    gap = @cfg.gap
    gap <?= (if @type == \column => scale.x.bandwidth! else scale.y.bandwidth!) - 1
    pos = (d) ~>
      if @type == \column => "translate(#{scale.x(d.name)},0)"
      else "translate(0,#{scale.y(d.name)})"
    # 長條外觀 ( cfg.bar ) 與數值標籤 ( cfg.label )
    bc = cfg.bar or {}
    radius = +bc.radius or 0
    max-w = +bc.max-width or 0
    inner-gap = +bc.inner-gap or 0
    bar-opacity = if bc.opacity? and !isNaN(+bc.opacity) => +bc.opacity else 1
    stroke-w = +bc.stroke-width or 0
    lc = cfg.label or {}
    nvis = series.filter((s, i) -> legend.is-visible i).length
    lmode = if lc.show => label-mode cfg, nvis else null
    lfmt = if lc.show => label-format cfg else null
    # 標籤候選 ( 位置在下面量過字寬後才決定 )
    lcands = []
    # 圓角: 長條起點那一端往基線外延伸 ( 見 shape ), 繪圖區要裁到基線為止
    clip.call @, radius > 0
    gj = join root: @g.subview, tag: \g, cls: \bar, data: @data
    gj.exit.map drop
    gj.enter.map (n) -> n.setAttribute \transform, pos(n.__data__)
    gj.nodes.map (n) -> tween n, {transform: pos(n.__data__)}
    gj.nodes.map (node, j) ->
      item = node.__data__
      [bars,offset] = [[],0]
      # alternative align base. required for dancing stack
      offset = (delta - base-offset[j])

      # use to tweak output size / offset. 1 = no modification
      sum = 1
      # and set sum to this for 100% stack bar
      if cfg.percent == true =>
        sum = item.size
          .filter((d,i) -> legend.is-visible(i))
          .reduce(((a,b) -> a + b),0) >? 1

      for idx from 0 til item.size.length =>
        size = item.size[idx]
        key = idx
        if !legend.is-visible(key) => continue

        bars.push datum = {
          raw: size
          percent: size / sum
          size: size / sum
          offset: offset / sum
          key: key
          group: item.name
          name: series[key].name or series[key].key
          unit: series[key].unit or ''
          order: bars.length
          subset: (if item.subset => ((item.subset.size or [])[idx] or 0) / sum else null)
          # legend 關掉但 legend.subset.mode 是 dim: 位置與總量都留著, 只是灰掉
          dimmed: !legend.is-selected(key)
        }
        # for auto-select + default data-accessor
        datum._raw = {} <<< datum
        # multiple bars
        if cfg.multiple == \split => offset += max-per-group[idx]
        # stack bar
        else if cfg.multiple == \stack => offset += size

      # 新進場的 rect 起始位置 ( 從基線長出來 )
      init = (n) ->
        if type == \column =>
          n.setAttribute \width, (scale.x.bandwidth! - 2) >? 1
          n.setAttribute \y, scale.y(0)
        else
          n.setAttribute \height, (scale.y.bandwidth! - 2) >? 1
          n.setAttribute \x, scale.x(0)

      # 各種排列方式下, 一段 ( d ) 的目標位置. v 是要畫的量 ( 主值 d.size 或子集 d.subset )
      geom = (d, v, removing) ->
        col = type == \column
        bw = if col => scale.x.bandwidth! else scale.y.bandwidth!
        # 量的那一軸 ( 長條長度方向 ) 與分類那一軸
        sv = if col => scale.y else scale.x
        [pv, ps, cv, cs] = if col => <[y height x width]> else <[x width y height]>
        a = {}
        # group bar
        if cfg.multiple == \group =>
          # 沒設組內間距與寬度上限時照原本的算法 ( 數值完全一樣 )
          if !(inner-gap or max-w) =>
            a[cv] = gap/2 + d.order * (bw - gap) / bars.length
            a[cs] = (bw - gap) / bars.length
          else
            n = bars.length
            room = bw - gap
            # 組內間距最多吃掉到每根剩 1px
            ig = if n > 1 => (Math.min(inner-gap, (room - n) / (n - 1)) >? 0) else 0
            w1 = (room - ig * (n - 1)) / n
            if max-w => w1 <?= max-w
            used = w1 * n + ig * (n - 1)
            a[cv] = gap/2 + (room - used) / 2 + d.order * (w1 + ig)
            a[cs] = w1
          a[pv] = Math.round(Math.min(sv(0), sv(v)))
        # stack bar
        else if cfg.multiple == \stack =>
          a[cv] = gap/2
          a[cs] = bw - gap
          if max-w and a[cs] > max-w =>
            a[cv] += (a[cs] - max-w) / 2
            a[cs] = max-w
          a[pv] = if removing => sv(d.offset + v/2)
          else Math.round(Math.min(sv(d.offset), sv(d.offset + v)))
        a[ps] = if removing => 0 else Math.round(Math.abs(sv(0) - sv(v)))
        a

      # 圓角只做在「最外端」: 分組的每一根、堆疊的最後一段 ( 數值不為 0 的 ).
      # SVG 的 rx 四個角都會圓, 所以:
      #  - 最外段從基線長出來時, 起點那一端往基線外多畫 rr, 由繪圖區的 clipPath 裁掉
      #  - 堆疊的最外段底下那兩個圓角缺口, 由前一段往外多畫 rr 補上 ( 前一段疊在下層, 只露出缺口 )
      # 回傳 rx, 並直接修改 a ( geom 的結果 )
      top = if cfg.multiple == \group => null else bars.filter((d) -> d.size).[* - 1]
      prev = if !top => null else bars.filter((d) -> d.size and d.order < top.order).[* - 1]
      shape = (d, v, a, main = true) ->
        if !(radius > 0) or !v or d._removing => return 0
        col = type == \column
        sv = if col => scale.y else scale.x
        [pv, ps, cs] = if col => <[y height width]> else <[x width height]>
        base = if cfg.multiple == \group => 0 else d.offset
        dir = if sv(base + v) > sv(base) => 1 else -1
        rr-of = (a, at-base) -> Math.min(radius, a[cs] / 2, (if at-base => a[ps] else a[ps] / 2)) >? 0
        if !top or d.key == top.key =>
          at-base = (base == 0)
          rr = rr-of a, at-base
          if at-base =>
            if dir > 0 => a[pv] -= rr
            a[ps] += rr
          return rr
        if main and prev and d.key == prev.key =>
          rr = rr-of geom(top, top.size), false
          if dir < 0 => a[pv] -= rr
          a[ps] += rr
        return 0
      set-rx = (n, rx) ->
        if rx => <[rx ry]>.map -> n.setAttribute it, rx
        else <[rx ry]>.map -> n.removeAttribute it

      color = (d) -> tint.get d.name, (if cfg.color-variant => ((j/data.length) - 0.5) else 0)
      fill = (d) ->
        # legend 關掉的只降透明 ( 見下面 fill-opacity ), 顏色留著才認得出是哪一項
        if !d.dimmed and partial and d.subset? => self.subset.color(color d) else color d
      fill-opacity = (d) -> bar-opacity * fill-opacity-of(d)
      fill-opacity-of = (d) ->
        if d.dimmed => return legend.opacity!
        if partial => return 1
        dim = (((cfg.common or {}).subset or {}).opacity ? 0.2)
        if binned =>
          if !(binding.value and filter = binding.value.filter) => return 1
          if !(sel = chart.utils.bin.select filter, binned.info) => return dim
          return if item.bin.index >= sel.0 and item.bin.index <= sel.1 => 1 else dim
        if !(binding.name and filter = binding.name.filter) => return 1
        if !(range = filter.value) => return 1
        if item.name in range => 1 else dim

      rj = join root: node, tag: \rect, cls: \data, data: bars, key: (d) -> d.key
      # 離場的往中間縮成 0 再移除. 還沒縮完又回來的 ( 同一個 key ) 會被 join 接回去繼續用
      rj.exit.map (n) ->
        n.__data__._removing = true
        tween n, geom(n.__data__, n.__data__.size, true), {remove: true}
      # 子集那一層要蓋在主值上面, 新進場的主值插到它前面
      first-subset = node.querySelector ':scope > rect.subset'
      rj.enter.map (n) ->
        if first-subset => node.insertBefore n, first-subset
        init n
      rj.nodes.map (n) ->
        d = n.__data__
        a = geom(d, d.size)
        set-rx n, shape(d, d.size, a)
        if stroke-w > 0 =>
          n.setAttribute \stroke, (if bc.stroke and bc.stroke != \auto => bc.stroke else color d)
          n.setAttribute \stroke-width, stroke-w
        else <[stroke stroke-width]>.map -> n.removeAttribute it
        tween n, (a <<< {fill: fill(d), "fill-opacity": fill-opacity(d)})

      # 數值標籤的候選: 每一段 ( 或堆疊的總和 ) 一個, 帶著長條的最終位置
      if lmode =>
        cat = if type == \column => scale.x(item.name) else scale.y(item.name)
        if lmode == \total =>
          segs = bars.filter (d) -> d.size and !d.dimmed
          if segs.length =>
            [s0, s1] = [segs.0, segs[* - 1]]
            [a0, a1] = [geom(s0, s0.size), geom(s1, s1.size)]
            lcands.push {
              key: "#{item.name}/total", kind: \total, cat, a0, a1
              text: lfmt(item.sum), fill: color(s1), opacity: fill-opacity-of(s1)
            }
        else
          bars.map (d) ->
            if !d.size or d.dimmed => return
            lcands.push {
              key: "#{item.name}/#{d.key}", kind: \seg, cat, a0: geom(d, d.size)
              text: lfmt(if cfg.percent => d.percent else d.raw)
              # 能不能往外放: 分組的每一根, 或堆疊的最外段
              outer: (!top or d.key == top.key)
              fill: color(d), opacity: fill-opacity-of(d), bar-opacity: fill-opacity(d)
            }

      # partial: 在同一格裡切出被選中的那一段, 不新增堆疊層 -
      # 真正的 stack bar 上再疊一層「其它」會讓堆疊的語意打架
      subsets = if !partial => [] else bars.filter (d) -> d.subset? and !d.dimmed
      pj = join root: node, tag: \rect, cls: \subset, data: subsets, key: (d) -> d.key
      pj.exit.map drop
      pj.enter.map (n) ->
        n.setAttribute \pointer-events, \none
        init n
      pj.nodes.map (n) ->
        d = n.__data__
        a = geom(d, d.subset)
        set-rx n, shape(d, d.subset, a, false)
        tween n, (a <<< {fill: color(d)})

    labels.call @, lcands

    if @cfg.brush.enabled =>
      @g.brush.style.display = \block
      @brush.attach @g.brush
    else @g.brush.style.display = \none
    @g.brush.querySelectorAll \rect.selection .forEach -> it.setAttribute \shape-rendering, \auto
    @legend.render!
    @yaxis.render!
    @xaxis.render!

  tick: ->
