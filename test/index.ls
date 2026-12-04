# bar 的 test case ( 用 @makechart/viewer 的 mctest 跑, 見 README / `npx mctest -h` )
#
# 資料都由固定種子產生, 改這裡會讓全部 snapshot 跟著變.

rnd = mctest.random 7
cats = <[apple banana peach orange]>
# opt.seed: 用自己的亂數. 在 step 裡 ( 執行時 ) 產生的資料要帶, 否則數字會隨之前跑過哪些 case 而變
fruit = (n = 11, opt = {}) ->
  g = if opt.seed? => mctest.random opt.seed else rnd
  raw: [0 til n].map (i) ->
    r = {name: "Y#{1995 + i}"}
    for k in cats => r[k] = +(g! * 10).toFixed(1)
    if opt.neg => r.banana = -r.banana
    r
  binding:
    size: cats.map (k) -> {key: k, unit: \KG}
    name: {key: \name}

# 0 ~ 100 的成績, 中間多兩邊少
scores = ->
  r = mctest.random 9
  raw: [0 til 200].map (i) ->
    score = Math.round(((r! + r! + r!) / 3) * 100)
    {id: "s#i", score, hours: +(r! * 5).toFixed(1), extra: +(r! * 2).toFixed(1)}
  binding: value: {key: \score, name: "score"}

subset-of = (d) ->
  r = mctest.random 3
  d.subset = d.raw.map (row) ->
    ret = {name: row.name}
    for k in cats => ret[k] = +(row[k] * r!).toFixed(1)
    ret
  d

data =
  fruit: fruit!
  single: do ->
    d = fruit 6
    d.binding.size = [d.binding.size.0]
    d
  many: fruit 40
  neg: fruit 8, {neg: true}
  longname: do ->
    d = fruit 5
    d.raw.map (r, i) -> r.name = "a quite long category name #i"
    d
  empty: {raw: [], binding: fruit!binding}
  # 20 個 2~3 字的中文人名, 單一系列 ( 類別軸標籤擠不擠 )
  people: do ->
    r = mctest.random 11
    sur = <[陳 林 黃 張 李 王 吳 劉 蔡 楊]>
    given = <[志明 春嬌 美玲 家豪 怡君 建宏 淑芬 冠宇 雅婷 俊傑 凡 枚莎 炳甫 宗翰 欣怡 承恩 佳穎 柏宇 詩涵 子軒]>
    raw: [0 til 20].map (i) -> {name: sur[i % 10] + given[i], votes: Math.round(1000 + r! * 9000)}
    binding: size: [{key: \votes, name: "得票"}], name: {key: \name}
  subset: subset-of fruit!
  # 直方圖: 原始數值, 沒有分組過. 綁 value 就會自動分組
  scores: scores!
  # 有綁 size: 各組加總而不是計數 ( 兩個 series )
  weighted: do ->
    d = scores!
    d.binding.size = [{key: \hours, unit: \h}, {key: \extra, unit: \h}]
    d
  # 編輯器自動綁定常把唯一的數值欄也給 size: 跟 value 同一欄時要算筆數, 不是加總
  same: do ->
    d = scores!
    d.binding.size = [{key: \score}]
    d
  # 連續值 ( 小數 )
  height: do ->
    r = mctest.random 5
    raw: [0 til 120].map -> {cm: +(150 + (r! + r! + r! + r!) * 10).toFixed(1)}
    binding: value: {key: \cm, unit: \cm}
  # 子集也是原始列, 要用同一組區間分
  ssub: do ->
    d = scores!
    d.subset = d.raw.filter (r, i) -> i % 3 == 0
    d
  # 5 個類別、2 個系列 ( 分組時每根夠寬, 標籤放得下 ). 自己的種子, 不影響其他資料
  few: do ->
    d = fruit 5, seed: 21
    d.binding.size = d.binding.size.slice 0, 2
    d

cases = []

# 基本排列: type x multiple x percent
mctest.combo({type: <[column bar]>, multiple: <[stack group]>, percent: [false, true]}).map (o) ->
  cases.push {name: "layout:#{mctest.label o}", data: \fruit, config: o}

# 各種資料形狀
for k in <[single many neg longname empty]> =>
  for type in <[column bar]> =>
    cases.push {name: "data:#k,type=#type", data: k, config: {type}}

# 圖例在下方: y 軸欄依標籤寬度, 不跟繪圖區重疊 ( 原本寫死 2em, 長標籤蓋到長條 )
no-overlap = (c) ->
  [y, v] = [c.layout.get-box(\yaxis), c.layout.get-box(\view)]
  if y.x + y.width > v.x + 1 => throw new Error("yaxis ( #{Math.round y.x}+#{Math.round y.width} ) overlaps view ( x #{Math.round v.x} )")
for type in <[column bar]> =>
  cases.push {name: "legend:bottom,longname,type=#type", data: \longname, config: {type, legend: {position: \bottom}}, steps: [no-overlap]}

# 類別軸的標籤: band 放得下一個字高就全部顯示 ( 縱軸堆疊的字不套並排用的 1.5em 間距 )
shown-labels = (a) -> a._ticks.filter (t) -> t.n.t.style.opacity == '1'
all-labels = (c) ->
  a = c.yaxis
  if shown-labels(a).length != c.data.length =>
    throw new Error("band #{c.scale.y.bandwidth!.toFixed 1}px 放得下, 卻只顯示 #{shown-labels(a).length} / #{c.data.length} 個標籤")
# 放不下而被藏起來的標籤: 滑鼠移到那一根 bar 上就亮出來, 移開恢復
peek-label = (c, ctx) ->
  a = c.yaxis
  t = a._ticks.find (t) -> t.n.t.style.opacity == '0'
  if !t => throw new Error("應該要有被藏起來的標籤")
  before = shown-labels(a).length
  bar = Array.from(c.svg.querySelectorAll \rect).find (n) -> n.__data__ and n.__data__.raw? and n.__data__.group == t.v
  bar.dispatchEvent new MouseEvent(\mousemove, {bubbles: true, clientX: 0, clientY: 0})
  if t.n.t.style.opacity != '1' => throw new Error("滑鼠移到 #{t.v} 上, 標籤沒有亮出來")
  ctx.snap \peek
  c.svg.dispatchEvent new PointerEvent(\pointerleave)
  if t.n.t.style.opacity != '0' or shown-labels(a).length != before => throw new Error("滑鼠移開後沒有恢復")
cases ++= [
  * name: "label:people,type=bar", data: \people, size: [480 460], config: {type: \bar}, steps: [all-labels]
  * name: "label:peek,type=bar", data: \many, config: {type: \bar}, steps: [peek-label]
  # 格子太矮 ( band 比字高 + 間距還小 ): 開 shrink 就縮字而不是抽稀
  * name: "label:shrink,type=bar", data: \people, size: [480 300], config: {type: \bar, yaxis: {label: {shrink: true}}}, steps: [all-labels]
  * name: "label:shrink-min,type=bar", data: \many, config: {type: \bar, yaxis: {label: {shrink: true, min-size: 8}}}
  * name: "sort:size-desc", config: {sort: {enabled: true, dimension: \size, dir: \desc}}
  * name: "sort:name-desc", config: {sort: {enabled: true, dimension: \name, dir: \desc}}
  * name: "gap:20", config: {gap: 20}
  * name: "brush:off", config: {brush: {enabled: false}}
  * name: "subset:partial", data: \subset, config: {common: {subset: {mode: \partial}}}
  * name: "subset:dim", data: \subset, config: {common: {subset: {mode: \dim}}}

  # 外部 filter -> brush 框跟著動, 框外變淡; 再清掉
  * name: "filter:external"
    steps:
      * (c, ctx) ->
          c.filter {name: {type: \index, value: <[Y1997 Y1998 Y1999]>}}
          ctx.snap \filtered
      * (c) -> c.filter {name: undefined}

  # 換資料: 舊的縮掉、新的長出來 ( 動畫 flush 到終點 )
  * name: "update:new-data"
    steps: [(c) -> d = fruit 7, seed: 17; c.set-raw d.raw, d.binding]

  # 直條換橫條時 brush 的拉桿要跟著換方向
  * name: "update:column-to-bar"
    steps:
      * (c, ctx) ->
          c.filter {name: {type: \index, value: <[Y1997 Y1998]>}}
          ctx.snap \column
      * (c) ->
          c.config {type: \bar}
          c.parse!; c.bind!; c.resize!; c.render!

  # 真的拖 brush ( pointer 事件 ), 圖要發出 filter
  * name: "brush:drag"
    steps:
      * (c, ctx) ->
          c._mctest-filter = []
          c.on \filter, -> c._mctest-filter.push it
          # brush 的 filter 有 debounce 150ms, engine 會等 DOM 安靜下來 ( quiet ) 才往下
          ctx.drag ctx.root.querySelector('rect.overlay'), [0.1, 0.5], [0.45, 0.5]
      * (c) ->
          f = c._mctest-filter[* - 1]
          if !(f and f.name and f.name.value.length) => throw new Error("drag 之後沒有發 filter")
]

# dancing ( 點繪圖區換對齊的 series ) 與 brush 都預設開著, 兩者共用繪圖區的點擊
cases ++= [
  # 沒有選取時點一下: 照常換對齊. 點擊 = 按下放開, 中間沒有 move ( 有 move 就算拖過, brush 會吞掉 click )
  * name: "dancing:click"
    steps:
      * (c, ctx) -> ctx.drag ctx.root.querySelector('rect.overlay'), [0.3, 0.5], [0.3, 0.5], 0
      * (c) -> if c.align-idx != 1 => throw new Error("點擊沒有換對齊: #{c.align-idx}")
  # 有選取時在選取框外點一下是清掉選取, 不該換對齊
  * name: "dancing:brush-clear"
    steps:
      * (c, ctx) -> ctx.drag ctx.root.querySelector('rect.overlay'), [0.1, 0.5], [0.45, 0.5]
      * (c, ctx) ->
          if !c.brush.selection! => throw new Error("drag 之後沒有選取")
          ctx.drag ctx.root.querySelector('rect.overlay'), [0.7, 0.5], [0.7, 0.5], 0
      * (c) ->
          if c.brush.selection! => throw new Error("點擊沒有清掉選取")
          if c.align-idx => throw new Error("清選取時換了對齊: #{c.align-idx}")
  # 重新餵資料 ( 儀表板裡別的圖篩選時 ) 對齊要留著; series 換了才重設
  * name: "dancing:keep-on-set-raw"
    steps:
      * (c, ctx) -> ctx.drag ctx.root.querySelector('rect.overlay'), [0.3, 0.5], [0.3, 0.5], 0
      * (c) ->
          d = fruit 5, seed: 13
          c.set-raw d.raw, d.binding
      * (c) ->
          if c.align-idx != 1 => throw new Error("set-raw 之後對齊被重設: #{c.align-idx}")
          d = fruit 5, seed: 13
          d.binding.size = [d.binding.size.0]
          c.set-raw d.raw, d.binding
      * (c) -> if c.align-idx => throw new Error("series 換了對齊沒有重設: #{c.align-idx}")
]

# chart.interactions! ( 哪個操作會發哪幾維的 filter ) 要等於 want
interactions-is = (want) -> (c) ->
  got = JSON.stringify c.interactions!
  if got != JSON.stringify(want) => throw new Error("interactions: #got, 應為 #{JSON.stringify want}")

# 只有 brush 會發 filter ( 點柱子是換對齊 ); brush 關掉就沒有操作能篩. 直方圖發的是 value
cases ++= [
  * name: "interactions:brush", steps: [interactions-is {brush: <[name]>}]
  * name: "interactions:no-brush", config: {brush: {enabled: false}}, steps: [interactions-is {}]
  * name: "interactions:bin", data: \scores, config: {gap: 0, bin: {enabled: true}}, steps: [interactions-is {brush: <[value]>}]
]

# 段落說明表要涵蓋這些段落. 路徑有沒有對到 mod.config 的段落由 viewer 在每個 case 檢查 ( konfig.tab.check )
tabinfo-ok = (c) ->
  tab = c.mod.tabinfo or {}
  for k in <[common common/subset xaxis xaxis/tick legend sort brush]> =>
    if !tab[k] => throw new Error("tabinfo 少了 #k")
cases.push {name: "tabinfo", steps: [tabinfo-ok]}

# 直方圖 ( 綁 value 時自動分組 )
cases ++= [
  * name: "bin:auto", data: \scores, config: {gap: 0, bin: {enabled: true}}
  * name: "bin:width=10", data: \scores, config: {gap: 0, bin: {enabled: true, width: 10}}
  * name: "bin:width=10,closed=right", data: \scores, config: {gap: 0, bin: {enabled: true, width: 10, closed: \right}}
  * name: "bin:anchor=5", data: \scores, config: {gap: 0, bin: {enabled: true, width: 10, anchor: 5}}
  * name: "bin:label=center", data: \scores, config: {gap: 0, bin: {enabled: true, width: 10, label: \center}}
  * name: "bin:label=start,format", data: \height, config: {gap: 0, bin: {enabled: true, width: 2.5, label: \start, format: \.1f}}
  * name: "bin:continuous", data: \height, config: {gap: 0, bin: {enabled: true}}
  * name: "bin:empty=false", data: \scores, config: {gap: 0, bin: {enabled: true, width: 4, empty: false}}
  * name: "bin:weighted", data: \weighted, config: {gap: 0, bin: {enabled: true, width: 10}}
  * name: "bin:size-same-as-value", data: \same, config: {gap: 0, bin: {enabled: true, width: 10}}
    steps: [(c) ->
      if c.data.0.size.length != 1 or c.data.reduce(((a, d) -> a + d.size.0), 0) != c.raw.length =>
        throw new Error("size 跟 value 同一欄時應該是筆數")
    ]
  * name: "bin:type=bar", data: \scores, config: {type: \bar, gap: 0, bin: {enabled: true, width: 10}}
  * name: "bin:subset-partial", data: \ssub, config: {gap: 0, bin: {enabled: true, width: 10}, common: {subset: {mode: \partial}}}
  * name: "bin:subset-shrink", data: \ssub, config: {gap: 0, bin: {enabled: true, width: 10}, common: {subset: {mode: \shrink}}}

  # 外部給原始數值的區間 -> brush 框到重疊的組
  * name: "bin:filter-external", data: \scores, config: {gap: 0, bin: {enabled: true, width: 10}}
    steps:
      * (c, ctx) ->
          c.filter {value: {type: \range, value: [40, 70], closed: \left}}
          ctx.snap \filtered
      * (c) -> c.filter {value: undefined}

  # 拖 brush: 發的是原始數值的區間 ( range ), 不是組的標籤
  * name: "bin:brush-drag", data: \scores, config: {gap: 0, bin: {enabled: true, width: 10}}
    steps:
      * (c, ctx) ->
          c._mctest-filter = []
          c.on \filter, -> c._mctest-filter.push it
          ctx.drag ctx.root.querySelector('rect.overlay'), [0.25, 0.5], [0.55, 0.5]
      * (c) ->
          f = (c._mctest-filter[* - 1] or {}).value
          if !(f and f.type == \range and f.value.length == 2) => throw new Error("drag 之後沒有發 range filter")
          if !(f.value.0 < f.value.1 and f.value.0 % 10 == 0 and f.value.1 % 10 == 0) =>
            throw new Error("range 沒有對齊組的邊界: #{JSON.stringify f}")
]

# 參考線 ( common.annotation.reference, 靠 mod.space 換座標 )
ref = (...rs) -> {common: {annotation: {reference: rs}}}
# 參考線畫在哪: 回傳 [x1, y1, x2, y2]. 驗算用, 不靠 snapshot 也看得出位置對不對
ref-lines = (c) -> Array.from(c.svg.querySelectorAll('g[data-type=annotation] line')).map (l) ->
  <[x1 y1 x2 y2]>.map -> +l.getAttribute(it)
near = (a, b) -> Math.abs(a - b) < 0.5

cases ++= [
  * name: "ref:value-axis", config: ref({axis: \y, value: 20, label: "target"})
    steps: [(c) ->
      ls = ref-lines c
      box = c.layout.get-box \view
      if !(ls.length == 1 and near(ls.0.1, box.y + c.scale.y(20))) => throw new Error("參考線不在 y = 20: #{JSON.stringify ls}")
    ]
  * name: "ref:type=bar", config: ({type: \bar} <<< ref({axis: \x, value: 20, label: "target"}))
  * name: "ref:category", config: ref({axis: \x, value: \Y1999, label: "Y1999"})
    steps: [(c) ->
      ls = ref-lines c
      box = c.layout.get-box \view
      x = box.x + c.scale.x(\Y1999) + c.scale.x.bandwidth! / 2
      if !(ls.length == 1 and near(ls.0.0, x)) => throw new Error("參考線不在 Y1999 那一格的中間: #{JSON.stringify ls}")
    ]
  # 值域外的不畫 ( 標籤也不畫 )
  * name: "ref:out-of-range", config: ref({axis: \y, value: 1000, label: "way up"}, {axis: \x, value: \nope})
    steps: [(c) ->
      if ref-lines(c).length => throw new Error("值域外的參考線不該畫")
      if c.svg.querySelector('g[data-type=annotation] text') => throw new Error("值域外的標籤不該畫")
    ]
  # 分組模式: 數值落在組內依比例內插. 62.5 在 60-69 那組 ( [60, 70) ) 的 1/4 處
  * name: "ref:bin", data: \scores, config: ({gap: 0, bin: {enabled: true, width: 10}} <<< ref(
      {axis: \x, value: 62.5, label: "mean"}
      {axis: \y, value: 30, label: "30"}
    ))
    steps: [(c) ->
      [lx] = ref-lines c
      box = c.layout.get-box \view
      d = c.data.find -> it.bin.x0 == 60
      x = box.x + c.scale.x(d.name) + c.scale.x.bandwidth! * 0.25
      if !(lx and near(lx.0, x)) => throw new Error("62.5 沒有畫在 60-69 的 1/4 處: #{JSON.stringify lx} vs #x")
    ]
  # 橫條: 第一組在最下面, 組內也要反過來 ( 數值越大越上面 )
  * name: "ref:bin,type=bar", data: \scores, config: ({type: \bar, gap: 0, bin: {enabled: true, width: 10}} <<< ref(
      {axis: \y, value: 62.5, label: "mean"}
    ))
    steps: [(c) ->
      [ly] = ref-lines c
      box = c.layout.get-box \view
      d = c.data.find -> it.bin.x0 == 60
      y = box.y + c.scale.y(d.name) + c.scale.y.bandwidth! * 0.75
      if !(ly and near(ly.1, y)) => throw new Error("62.5 沒有畫在 60-69 由下往上的 1/4 處: #{JSON.stringify ly} vs #y")
    ]
]

# crossfilter: 兩張 bar 用 @plotdb/dash 串起來
rows = do ->
  r = mctest.random 11
  ret = []
  for region in <[North South East West]> => for cat in <[book music film]> => for m from 1 to 3 =>
    ret.push {region, cat, month: "M#m", amount: Math.round(r! * 100)}
  ret

board-def =
  data: {type: \inline, rows}
  layout: {col: <[1fr 1fr]>, row: <[1fr]>, gap: \8px}
  panels:
    * id: \region, title: "region"
      chart: {name: "@makechart/bar"}
      data: {groupby: \region, measures: [{name: \amount, field: \amount, op: \sum}]}
      compare: {exclude-self: true}
      cfg: {common: {subset: {mode: \partial}}, legend: {enabled: false}}
    * id: \cat, title: "category"
      chart: {name: "@makechart/bar"}
      data: {groupby: \cat, measures: [{name: \amount, field: \amount, op: \sum}]}
      compare: {exclude-self: true}
      cfg: {type: \bar, common: {subset: {mode: \partial}}, legend: {enabled: false}}

cases ++= [
  * name: "dash:init", dash: {def: board-def, size: [900, 320]}
  # board 直接設 filter: 另一張圖要畫出子集
  * name: "dash:board-filter", dash: {def: board-def, size: [900, 320]}
    steps:
      * (b, ctx) ->
          b.set-filter \region, {field: \region, values: <[North East]>}
          ctx.snap \region-filtered
      * (b) -> b.clear-filter!
  # 從圖發 filter ( 等同使用者操作 ): board 收到後更新其他圖, 自己的 brush 框留著
  * name: "dash:chart-filter", dash: {def: board-def, size: [900, 320]}
    steps: [
      (b, ctx) ->
        ctx.chart(\cat).filter {name: {type: \index, value: <[music]>}}, true
    ]
  # 拖 brush
  * name: "dash:brush-drag", dash: {def: board-def, size: [900, 320]}
    steps:
      * (b, ctx) ->
          ctx.drag ctx.root.querySelector('rect.overlay'), [0.05, 0.5], [0.5, 0.5]
      * (b) ->
          if !b.filter-of(\region) => throw new Error("brush 之後 board 沒有 region 的 filter")
]

# 直方圖 x 長條: 直方圖吃原始列 ( data.raw ), brush 發的是 amount 的區間
hist-def =
  data: {type: \inline, rows}
  layout: {col: <[1fr 1fr]>, row: <[1fr]>, gap: \8px}
  panels:
    * id: \hist, title: "amount"
      chart: {name: "@makechart/bar"}
      # raw 模式推不出 binding ( meta.fields 是空的 ), 要明寫
      data: {raw: true, compare: {exclude-self: true}}
      binding: {value: {key: \amount}}
      cfg: {gap: 0, bin: {enabled: true, width: 10}, common: {subset: {mode: \partial}}, legend: {enabled: false}}
    * id: \region, title: "region"
      chart: {name: "@makechart/bar"}
      data: {groupby: \region, measures: [{name: \amount, field: \amount, op: \sum}]}
      compare: {exclude-self: true}
      cfg: {common: {subset: {mode: \partial}}, legend: {enabled: false}}

cases ++= [
  * name: "dash:hist-init", dash: {def: hist-def, size: [900, 320]}
  # 拖直方圖的 brush: board 收到 amount 的 range ( 對齊組的邊界, 左閉 ), region 那張畫出子集
  * name: "dash:hist-brush", dash: {def: hist-def, size: [900, 320]}
    steps:
      * (b, ctx) ->
          ctx.drag ctx.root.querySelector('rect.overlay'), [0.3, 0.5], [0.6, 0.5]
      * (b, ctx) ->
          f = b.filter-of \hist, \value
          if !(f and f.type == \range and f.field == \amount and f.closed == \left) =>
            throw new Error("brush 之後 board 沒有 amount 的 range filter: #{JSON.stringify f}")
          if !(f.values.0 % 10 == 0 and f.values.1 % 10 == 0) => throw new Error("range 沒有對齊組的邊界: #{JSON.stringify f}")
          ctx.snap \brushed
  # 反向: region 篩選 -> 直方圖用同一組區間畫子集
  * name: "dash:hist-subset", dash: {def: hist-def, size: [900, 320]}
    steps: [(b) -> b.set-filter \region, {field: \region, values: <[North]>}]
]

# 樣式預設集 ( mod.styles ): 直接拿 mod 裡的 config 套, 跟網站一樣只合併部分設定. 資料用固定種子的 fruit
style = (id) -> (c) ->
  c.config c.mod.styles.find(-> it.id == id).config
  c.resize!
  c.render!
style-ids = <[default rounded labeled slim minimal outline]>
style-ids.map (id) ->
  cases.push {name: "style-#id", data: \fruit, steps: [style id]}

# 長條都畫出來了, 位置與大小都是數字 ( 沒有 NaN )
bars-ok = (c) ->
  rs = Array.from(c.svg.querySelectorAll 'g.bar > rect.data')
  if !rs.length => throw new Error("沒有畫出長條")
  for r in rs => for k in <[x y width height]> =>
    if isNaN(+r.getAttribute k) => throw new Error("長條的 #k 是 #{r.getAttribute k}")
# 數值標籤: 都在繪圖區裡, 彼此不重疊
labels-ok = (min = 1) -> (c) ->
  ns = Array.from(c.svg.querySelectorAll 'g.labels > text.label')
  if ns.length < min => throw new Error("標籤只有 #{ns.length} 個, 至少要 #min 個")
  box = c.layout.get-box \view
  bs = ns.map -> it.getBBox!
  for b, i in bs
    if b.x < -0.5 or b.y < -0.5 or b.x + b.width > box.width + 0.5 or b.y + b.height > box.height + 0.5 =>
      throw new Error("標籤 #{ns[i].textContent} 超出繪圖區: #{JSON.stringify [b.x, b.y, b.width, b.height]}")
    for j from i + 1 til bs.length
      o = bs[j]
      if b.x + 0.5 < o.x + o.width and o.x + 0.5 < b.x + b.width and b.y + 0.5 < o.y + o.height and o.y + 0.5 < b.y + b.height =>
        throw new Error("標籤 #{ns[i].textContent} 與 #{ns[j].textContent} 重疊")
# 樣式只管外觀: 套了之後結構設定 ( type / multiple / percent / bin ) 要跟原本一樣
keeps = (want) -> (c) ->
  for k, v of want when k in <[type multiple percent bin]>
    got = if k == \bin => c.cfg.bin.enabled else c.cfg[k]
    exp = if k == \bin => v.enabled else v
    if got != exp => throw new Error("套樣式之後 #k 變成 #{JSON.stringify got}, 應為 #{JSON.stringify exp}")

# 樣式套到內建圖表的各種結構上 ( 橫條、分組、100% 堆疊、直方圖 ) 不會壞
structs =
  * name: "type=bar", data: \fruit, config: {type: \bar}
  * name: "multiple=group", data: \few, config: {multiple: \group}
  * name: "percent", data: \fruit, config: {percent: true}
  * name: "bin", data: \scores, config: {gap: 0, bin: {enabled: true, width: 10}}
for id in <[labeled rounded outline slim]> => for st in structs =>
  cases.push {name: "style-#id,#{st.name}", data: st.data, config: st.config, steps: [style(id), keeps(st.config), bars-ok]}

# 圓角 ( bar.radius ): 只圓外端; 堆疊只圓整根的最外端
cases ++= [
  * name: "radius:stack", data: \fruit, config: {bar: {radius: 6}}, steps: [bars-ok]
  * name: "radius:stack,type=bar", data: \fruit, config: {type: \bar, bar: {radius: 6}}, steps: [bars-ok]
  * name: "radius:group", data: \few, config: {multiple: \group, bar: {radius: 100}}, steps: [bars-ok]
  * name: "radius:single,type=bar", data: \single, config: {type: \bar, gap: 8, bar: {radius: 100}}, steps: [bars-ok]
  * name: "radius:percent", data: \fruit, config: {percent: true, bar: {radius: 10}}, steps: [bars-ok]
  # 圓角拿掉: clipPath 與 rx 都要清掉, 跟沒設過一樣
  * name: "radius:off", data: \fruit, config: {bar: {radius: 6}}
    steps: [(c) ->
      c.config {bar: {radius: 0}}
      c.resize!; c.render!
      if c.svg.querySelector('clipPath') or c.svg.querySelector('rect[rx]') => throw new Error("圓角關掉後還留著 clipPath 或 rx")
    ]
]

# 長條的其他外觀: 寬度上限、組內間距、外框
cases ++= [
  * name: "bar:max-width", data: \fruit, config: {bar: {max-width: 12}}, steps: [bars-ok]
  * name: "bar:max-width,inner-gap,group", data: \few, config: {multiple: \group, bar: {max-width: 20, inner-gap: 4}}, steps: [bars-ok]
  * name: "bar:stroke", data: \few, config: {bar: {stroke-width: 2, stroke: \#333}}, steps: [bars-ok]
  * name: "bar:outline,type=bar", data: \few, config: {type: \bar, multiple: \group, bar: {opacity: 0.2, stroke-width: 1.5}}, steps: [bars-ok]
]

# 數值標籤 ( label ): 直 / 橫、單一系列、堆疊、分組、percent; 放不下的移到外面或藏起來
cases ++= [
  * name: "label:single", data: \single, config: {label: {show: true}}, steps: [labels-ok 6]
  * name: "label:single,type=bar", data: \single, config: {type: \bar, label: {show: true}}, steps: [labels-ok 6]
  * name: "label:single,inside", data: \single, config: {label: {show: true, position: \inside}}, steps: [labels-ok 6]
  * name: "label:stack", data: \fruit, config: {label: {show: true}}, steps: [labels-ok 20]
  * name: "label:stack,type=bar", data: \fruit, config: {type: \bar, label: {show: true}}, steps: [labels-ok 20]
  # 堆疊選 outside: 整根末端標總和
  * name: "label:stack,outside", data: \fruit, config: {label: {show: true, position: \outside}}
    steps: [labels-ok(11), (c) ->
      ns = Array.from(c.svg.querySelectorAll 'g.labels > text.label')
      if ns.length != c.data.length => throw new Error("應該每根一個總和標籤: #{ns.length}")
    ]
  * name: "label:stack,outside,type=bar", data: \fruit, config: {type: \bar, label: {show: true, position: \outside}}, steps: [labels-ok 11]
  * name: "label:group", data: \few, config: {multiple: \group, label: {show: true}}, steps: [labels-ok 10]
  * name: "label:group,type=bar", data: \few, config: {type: \bar, multiple: \group, label: {show: true}}, steps: [labels-ok 10]
  # percent: 標的是比例
  * name: "label:percent", data: \fruit, config: {percent: true, label: {show: true}}
    steps: [labels-ok(12), (c) ->
      if !Array.from(c.svg.querySelectorAll 'g.labels > text.label').every(-> /%$/.test it.textContent) => throw new Error("percent 時標籤應該是百分比")
    ]
  * name: "label:percent,type=bar,format", data: \fruit, config: {type: \bar, percent: true, label: {show: true, format: \.1%, size: 10}}, steps: [labels-ok 10]
  # 擠: 40 根的堆疊多數放不下, 藏起來而不是疊在一起
  * name: "label:many,stack", data: \many, config: {label: {show: true}}, steps: [labels-ok 0]
  * name: "label:many,type=bar", data: \many, config: {type: \bar, label: {show: true}}, steps: [labels-ok 0]
  * name: "label:bin", data: \scores, config: {gap: 0, bin: {enabled: true, width: 10}, label: {show: true}}, steps: [labels-ok 5]
  # 標籤關掉: 整層拿掉
  * name: "label:off", data: \fruit, config: {label: {show: true}}
    steps: [(c) ->
      c.config {label: {show: false}}
      c.resize!; c.render!
      if c.svg.querySelector('g.labels') => throw new Error("標籤關掉後還留著")
    ]
]

mctest.suite {data, cases, size: [480, 300]}
