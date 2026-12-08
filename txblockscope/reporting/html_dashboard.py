"""Generates a zero-dependency, offline interactive single-file HTML analysis workbench."""
from __future__ import annotations

import html
import json
from datetime import datetime
from pathlib import Path
from typing import Any, Dict


def build_html_dashboard(bundle: Dict[str, Any], output_path: Path | str) -> Path:
    out = Path(output_path)
    out.parent.mkdir(parents=True, exist_ok=True)

    payload_json = json.dumps(bundle, ensure_ascii=False).replace("</script>", "<\\/script>")
    generated_at = bundle.get("generated_at") or datetime.now().strftime("%Y-%m-%d %H:%M:%S")

    doc = f"""<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="UTF-8" />
<meta name="viewport" content="width=device-width, initial-scale=1.0" />
<title>TxBlockScope — 区块链交易阻止机制全栈分析与绕过探测报告</title>
<style>
  :root {{
    --bg: #0b1120;
    --panel: #111827;
    --panel-alt: #1e293b;
    --border: #334155;
    --text: #f1f5f9;
    --muted: #94a3b8;
    --accent: #38bdf8;
    --accent-2: #34d399;
    --warn: #fbbf24;
    --danger: #f87171;
    --purple: #a78bfa;
  }}
  * {{ box-sizing: border-box; }}
  body {{
    margin: 0;
    font-family: "Microsoft YaHei", "PingFang SC", -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
    background: var(--bg);
    color: var(--text);
    line-height: 1.55;
  }}
  header {{
    background: linear-gradient(135deg, #0f172a 0%, #162447 60%, #0f2942 100%);
    border-bottom: 1px solid var(--border);
    padding: 24px 36px;
  }}
  .header-top {{
    display: flex;
    justify-content: space-between;
    align-items: flex-start;
    gap: 16px;
    flex-wrap: wrap;
  }}
  .badge-course {{
    display: inline-block;
    font-size: 12px;
    font-weight: 600;
    letter-spacing: 0.06em;
    color: var(--accent);
    background: rgba(56, 189, 248, 0.12);
    border: 1px solid rgba(56, 189, 248, 0.35);
    padding: 4px 10px;
    border-radius: 999px;
    margin-bottom: 8px;
  }}
  h1 {{ margin: 0 0 6px 0; font-size: 24px; font-weight: 700; }}
  .subtitle {{ color: var(--muted); font-size: 14px; margin: 0; }}
  .meta-box {{
    text-align: right;
    font-size: 12px;
    color: var(--muted);
    background: rgba(15, 23, 42, 0.65);
    padding: 10px 14px;
    border-radius: 8px;
    border: 1px solid var(--border);
  }}
  nav.tabs {{
    display: flex;
    gap: 8px;
    padding: 12px 36px;
    background: #0f172a;
    border-bottom: 1px solid var(--border);
    position: sticky;
    top: 0;
    z-index: 20;
    flex-wrap: wrap;
  }}
  .tab-btn {{
    background: transparent;
    color: var(--muted);
    border: 1px solid transparent;
    padding: 8px 16px;
    border-radius: 8px;
    cursor: pointer;
    font-size: 14px;
    font-weight: 600;
    transition: all 0.15s;
  }}
  .tab-btn:hover {{ color: var(--text); background: rgba(255,255,255,0.04); }}
  .tab-btn.active {{
    color: #0b1120;
    background: var(--accent);
    border-color: var(--accent);
  }}
  main {{ max-width: 1440px; margin: 0 auto; padding: 24px 36px 64px; }}
  .view {{ display: none; }}
  .view.active {{ display: block; }}
  .kpi-grid {{
    display: grid;
    grid-template-columns: repeat(auto-fit, minmax(220px, 1fr));
    gap: 16px;
    margin-bottom: 24px;
  }}
  .kpi-card {{
    background: var(--panel);
    border: 1px solid var(--border);
    border-radius: 12px;
    padding: 18px 20px;
  }}
  .kpi-label {{ font-size: 12px; color: var(--muted); margin-bottom: 6px; }}
  .kpi-val {{ font-size: 28px; font-weight: 700; color: var(--accent); }}
  .kpi-sub {{ font-size: 12px; color: var(--muted); margin-top: 4px; }}
  .card {{
    background: var(--panel);
    border: 1px solid var(--border);
    border-radius: 12px;
    padding: 20px 24px;
    margin-bottom: 20px;
  }}
  .card h2 {{ margin: 0 0 12px 0; font-size: 18px; color: var(--text); }}
  .card h3 {{ margin: 0 0 10px 0; font-size: 15px; color: var(--accent); }}
  .grid-2 {{
    display: grid;
    grid-template-columns: 1.1fr 1fr;
    gap: 20px;
  }}
  @media (max-width: 1024px) {{ .grid-2 {{ grid-template-columns: 1fr; }} }}
  table {{
    width: 100%;
    border-collapse: collapse;
    font-size: 13px;
  }}
  th, td {{
    padding: 10px 10px;
    border-bottom: 1px solid rgba(51, 65, 85, 0.7);
    text-align: left;
    vertical-align: middle;
  }}
  th {{
    background: #172033;
    color: #cbd5e1;
    font-weight: 600;
    position: sticky;
    top: 52px;
  }}
  tr:hover td {{ background: rgba(56, 189, 248, 0.04); }}
  .pill {{
    display: inline-block;
    padding: 2px 8px;
    border-radius: 6px;
    font-size: 11px;
    font-weight: 600;
  }}
  .pill-ok {{ background: rgba(52, 211, 153, 0.15); color: #34d399; border: 1px solid rgba(52,211,153,0.35); }}
  .pill-bad {{ background: rgba(248, 113, 113, 0.15); color: #f87171; border: 1px solid rgba(248,113,113,0.35); }}
  .pill-warn {{ background: rgba(251, 191, 36, 0.15); color: #fbbf24; border: 1px solid rgba(251,191,36,0.35); }}
  .pill-info {{ background: rgba(56, 189, 248, 0.15); color: #38bdf8; border: 1px solid rgba(56,189,248,0.35); }}
  .filter-bar {{
    display: flex;
    gap: 8px;
    margin-bottom: 14px;
    flex-wrap: wrap;
    align-items: center;
  }}
  .filter-chip {{
    background: var(--panel-alt);
    color: var(--text);
    border: 1px solid var(--border);
    padding: 5px 12px;
    border-radius: 999px;
    font-size: 12px;
    cursor: pointer;
  }}
  .filter-chip.active {{ background: var(--accent); color: #0b1120; border-color: var(--accent); font-weight: 700; }}
  .poc-card {{
    background: #131c2e;
    border: 1px solid var(--border);
    border-left: 4px solid var(--danger);
    border-radius: 10px;
    padding: 16px 18px;
    margin-bottom: 14px;
  }}
  .poc-card.HIGH {{ border-left-color: #fb923c; }}
  .poc-card.MEDIUM {{ border-left-color: var(--warn); }}
  .poc-header {{
    display: flex;
    justify-content: space-between;
    align-items: center;
    cursor: pointer;
    gap: 12px;
  }}
  .poc-steps {{
    margin-top: 12px;
    padding-top: 12px;
    border-top: 1px dashed var(--border);
    display: none;
  }}
  .poc-card.open .poc-steps {{ display: block; }}
  code, pre {{
    font-family: Consolas, "JetBrains Mono", monospace;
    font-size: 12px;
  }}
  pre.cmd {{
    background: #090d16;
    border: 1px solid var(--border);
    padding: 8px 12px;
    border-radius: 6px;
    overflow-x: auto;
    color: #7dd3fc;
  }}
  .layer-stack {{
    display: grid;
    gap: 10px;
  }}
  .layer-row {{
    display: grid;
    grid-template-columns: 200px 1fr 240px;
    gap: 14px;
    align-items: center;
    padding: 12px 16px;
    border-radius: 10px;
    background: #152036;
    border: 1px solid var(--border);
  }}
  @media (max-width: 900px) {{ .layer-row {{ grid-template-columns: 1fr; }} }}
  .score-bar {{
    display: inline-block;
    width: 68px;
    height: 8px;
    background: #1e293b;
    border-radius: 99px;
    overflow: hidden;
    vertical-align: middle;
    margin-right: 6px;
  }}
  .score-fill {{ height: 100%; background: linear-gradient(90deg, #38bdf8, #34d399); }}
  a {{ color: var(--accent); text-decoration: none; }}
  a:hover {{ text-decoration: underline; }}
  .selector-checks {{ display: flex; flex-wrap: wrap; gap: 8px; margin-bottom: 12px; }}
  .selector-checks label {{
    font-size: 12px;
    background: #172033;
    border: 1px solid var(--border);
    padding: 4px 10px;
    border-radius: 6px;
    cursor: pointer;
  }}
</style>
</head>
<body>
<header>
  <div class="header-top">
    <div>
      <span class="badge-course">MSBD5017 · P13 · AUTOMATED BLOCKING &amp; EVASION ANALYSIS</span>
      <h1>TxBlockScope：区块链交易阻止机制全栈分析与绕过探测平台</h1>
      <p class="subtitle">覆盖 L0 准入层 · L1 共识排序层 · L2 协议原生层 · L3 智能合约层 · 跨链凭证层 ｜ 静态控制流扫描 + Anvil 动态对抗探针 + 以太坊主网真实冻结取证</p>
    </div>
    <div class="meta-box">
      <div>作者：<strong>Zhou Yun</strong></div>
      <div>生成时间：{html.escape(generated_at)}</div>
      <div id="meta-digest">离线可验证单文件报告</div>
    </div>
  </div>
</header>

<nav class="tabs">
  <button class="tab-btn active" onclick="switchTab('overview', this)">1. 全栈总览与分类学</button>
  <button class="tab-btn" onclick="switchTab('matrix', this)">2. 多维评估矩阵与雷达对比</button>
  <button class="tab-btn" onclick="switchTab('pocs', this)">3. 自动化绕过 PoC 回放 (<span id="poc-count-tab">0</span>)</button>
  <button class="tab-btn" onclick="switchTab('static', this)">4. 静态源码语义扫描</button>
  <button class="tab-btn" onclick="switchTab('forensics', this)">5. 主网真实冻结取证大盘</button>
</nav>

<main>
  <!-- TAB 1: OVERVIEW -->
  <section id="view-overview" class="view active">
    <div class="kpi-grid" id="kpi-container"></div>
    <div class="grid-2">
      <div class="card">
        <h2>全栈交易阻止分类体系（Four-Layer + Cross-Chain Taxonomy）</h2>
        <div class="layer-stack" id="taxonomy-stack"></div>
      </div>
      <div class="card">
        <h2>核心实证发现摘要</h2>
        <div id="key-findings"></div>
      </div>
    </div>
  </section>

  <!-- TAB 2: MATRIX & RADAR -->
  <section id="view-matrix" class="view">
    <div class="grid-2">
      <div class="card">
        <h2>交互式六维安全完备性雷达对比</h2>
        <p style="font-size:12px;color:var(--muted);margin-top:0;">勾选 2–4 个目标机制实时叠加对比其在六个阻断与效率维度的表现：</p>
        <div class="selector-checks" id="radar-selectors"></div>
        <div id="radar-svg-box" style="display:flex;justify-content:center;align-items:center;min-height:340px;"></div>
      </div>
      <div class="card">
        <h2>综合完备性得分排行（0–100）</h2>
        <div id="ranking-bars"></div>
      </div>
    </div>

    <div class="card">
      <h2>全量目标动态对抗探针矩阵（Static + 6 Dynamic Probes）</h2>
      <div class="filter-bar" id="layer-filters"></div>
      <div style="overflow-x:auto;">
        <table id="matrix-table">
          <thead>
            <tr>
              <th>目标机制 / 代币</th>
              <th>所属层级</th>
              <th>阻断范式</th>
              <th>禁转出 (Send)</th>
              <th>禁转入 (Receive)</th>
              <th>防预授权代扣</th>
              <th>防 Wrapper 逃逸</th>
              <th>防 AMM LP 逃逸</th>
              <th>防同块 PGA 抢跑</th>
              <th>链上清退追回</th>
              <th>正常转账 Gas</th>
              <th>综合评分</th>
            </tr>
          </thead>
          <tbody id="matrix-tbody"></tbody>
        </table>
      </div>
    </div>
  </section>

  <!-- TAB 3: POCS -->
  <section id="view-pocs" class="view">
    <div class="card">
      <h2>自动化生成的绕过与缺陷可重放 PoC 列表</h2>
      <p style="font-size:13px;color:var(--muted);margin-top:0;">点击任一卡片展开查看沙盒实测完整交易步骤、真实交易哈希、Gas 消耗及一键复现命令：</p>
      <div id="poc-list"></div>
    </div>
  </section>

  <!-- TAB 4: STATIC -->
  <section id="view-static" class="view">
    <div class="card">
      <h2>Solidity 静态控制流、管理原语与函数入口保护覆盖矩阵</h2>
      <div style="overflow-x:auto;">
        <table>
          <thead>
            <tr>
              <th>合约目标</th>
              <th>源码来源</th>
              <th>识别状态变量</th>
              <th>冻结 / 清退管理接口</th>
              <th>transfer 覆盖</th>
              <th>transferFrom 覆盖</th>
              <th>approve 覆盖</th>
              <th>静态告警数</th>
            </tr>
          </thead>
          <tbody id="static-tbody"></tbody>
        </table>
      </div>
    </div>
    <div class="card">
      <h2>静态语义告警明细</h2>
      <div id="static-alerts-box"></div>
    </div>
  </section>

  <!-- TAB 5: FORENSICS -->
  <section id="view-forensics" class="view">
    <div class="kpi-grid" id="forensics-kpis"></div>
    <div class="grid-2">
      <div class="card">
        <h2>主网各大稳定币冻结事件实证对比</h2>
        <div style="overflow-x:auto;" id="forensics-token-table"></div>
      </div>
      <div class="card">
        <h2>拉黑前后资金逃逸与误转入锁死可视化对比</h2>
        <div id="forensics-chart-box"></div>
      </div>
    </div>
    <div class="card">
      <h2>真实以太坊主网典型案例核验表（附 Etherscan 哈希）</h2>
      <div style="overflow-x:auto;">
        <table>
          <thead>
            <tr>
              <th>代币</th>
              <th>现象类别</th>
              <th>受限目标地址</th>
              <th>冻结区块 / 位置</th>
              <th>冻结交易哈希</th>
              <th>关联转账区块 / 位置</th>
              <th>关联转账金额</th>
              <th>说明</th>
            </tr>
          </thead>
          <tbody id="forensics-cases-tbody"></tbody>
        </table>
      </div>
    </div>
  </section>
</main>

<script id="txblock-data" type="application/json">{payload_json}</script>
<script>
const DATA = JSON.parse(document.getElementById('txblock-data').textContent);
const TARGETS = DATA.targets || [];
const POCS = DATA.all_pocs || [];
const FORENSICS = DATA.forensics || {{}};

function esc(s) {{
  return String(s ?? '').replace(/[&<>"']/g, m => ({{'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}}[m]));
}}

function switchTab(id, btn) {{
  document.querySelectorAll('.view').forEach(v => v.classList.remove('active'));
  document.querySelectorAll('.tab-btn').forEach(b => b.classList.remove('active'));
  document.getElementById('view-' + id).classList.add('active');
  btn.classList.add('active');
}}

function boolPill(val, goodText='已拦截', badText='可绕过/漏拦') {{
  if (val === true || val === 'BLOCKED' || val === 'PROTECTED') return `<span class="pill pill-ok">${{goodText}}</span>`;
  if (val === false || val === 'BYPASSED' || val === 'EXPOSED') return `<span class="pill pill-bad">${{badText}}</span>`;
  if (val === 'PARTIAL') return `<span class="pill pill-warn">部分保护</span>`;
  return `<span class="pill pill-info">${{esc(val ?? 'N/A')}}</span>`;
}}

function renderOverview() {{
  document.getElementById('poc-count-tab').textContent = POCS.length;
  const fTotal = FORENSICS.total_events || 0;
  const trappedUsd = FORENSICS.total_post_freeze_trapped_usd || 0;
  const escapeUsd = FORENSICS.total_pre_or_same_block_escape_usd || 0;

  const kpis = [
    {{ label: '全栈评测目标机制数', val: TARGETS.length, sub: '横跨 L0 准入 / L1 排序 / L2 原生 / L3 合约 / 跨链桥' }},
    {{ label: '自动检出绕过/缺陷 PoC', val: POCS.length, sub: '含单向漏拦、预授权代扣、Wrapper/LP 衍生逃逸与同块抢跑' }},
    {{ label: '以太坊主网真实冻结取证', val: fTotal + ' 起', sub: '覆盖 USDT · USDC · PYUSD 真实历史链上回执' }},
    {{ label: '主网拉黑后误入账锁死总额', val: '$' + Number(trappedUsd).toLocaleString(undefined, {{maximumFractionDigits:0}}), sub: '主因：USDT 单向仅拦发送方、未拦接收方' }},
  ];
  document.getElementById('kpi-container').innerHTML = kpis.map(k => `
    <div class="kpi-card">
      <div class="kpi-label">${{esc(k.label)}}</div>
      <div class="kpi-val">${{esc(k.val)}}</div>
      <div class="kpi-sub">${{esc(k.sub)}}</div>
    </div>
  `).join('');

  const layers = [
    ['L0 传播与准入层', 'HKChain CheckTx AnteHandler', '入池前零 Gas 拒止；跨节点依赖名单新鲜度同步'],
    ['L1 共识块内排序层', 'HKChain PrepareProposal 优先排序', '候选块内强制将有效制裁更新提至转账前，消除同块抢跑'],
    ['L2 协议原生资产层', 'HKChain Precompile / Solana SPL & Token-2022 / XRPL', '虚拟机内置高性能冻结；XRPL Individual Freeze 存在收款敞口'],
    ['L3 智能合约标准层', 'USDT / USDC / PYUSD / PAXG / ERC-3643 T-REX 等', '黑名单普遍暴露于预包装 Wrapper/AMM LP 逃逸；ERC-3643 白名单免疫'],
    ['跨链桥与映射凭证层', 'ICS-20 IBC & OP Stack Standard Bridge', '源链冻结存在跨链同步时差，需 Continuous 策略锁住目的链二级流转'],
  ];
  document.getElementById('taxonomy-stack').innerHTML = layers.map(l => `
    <div class="layer-row">
      <div><strong style="color:var(--accent)">${{esc(l[0])}}</strong></div>
      <div style="font-size:13px;">${{esc(l[1])}}</div>
      <div style="font-size:12px;color:var(--muted);">${{esc(l[2])}}</div>
    </div>
  `).join('');

  const findings = [
    '<strong>1. 黑名单机制的结构性盲区（DeFi 组合逃逸）</strong>：实测表明，即便是双向检查严密的 Circle USDC 与 PayPal PYUSD，只要持有者在冻结前将资产存入无许可 Wrapper 或 AMM 池铸造衍生份额（wToken / LP），冻结后仍可 100% 转让份额由第三方赎回底层资产；唯有 <strong>ERC-3643 身份白名单</strong> 与 <strong>合约接收守卫（Contract-Hook Guard）</strong> 能从根源阻断匿名包装合约持币。',
    '<strong>2. 方向性与授权残留漏洞高频出现</strong>：Legacy USDT 因 <code>transfer</code> 未校验 <code>_to</code> 导致被拉黑地址成为“只进不出资金黑洞”；<code>transferFrom</code> 漏检 <code>from</code> 或使用 <code>tx.origin</code> 则会被预授权共犯在冻结后一键搬空余额。',
    '<strong>3. 共识排序决定同块抢跑成败</strong>：在标准 EVM Gas 竞价（PGA）下，目标监测到冻结广播后仅需加价 Priority Fee 即可在同一区块排在冻结前逃逸；仅 L1 <code>PrepareProposal</code> 协议级更新优先能实现同块零逃逸。',
    `<strong>4. 主网真实数据印证实验室结论</strong>：在对主网 ${{fTotal}} 起真实冻结事件的回溯中，观测到临块/同块抢跑撤离约 <strong>$${{Number(escapeUsd).toLocaleString(undefined,{{maximumFractionDigits:0}})}}</strong>，且 USDT 地址在被拉黑后仍持续发生多笔真实外部误转入锁死，而 USDC / PYUSD 拉黑后入账严格为 0。`
  ];
  document.getElementById('key-findings').innerHTML = findings.map(f => `<p style="font-size:13.5px;margin:0 0 12px 0;">${{f}}</p>`).join('');
}}

let currentLayerFilter = 'ALL';
function renderMatrix() {{
  const layers = ['ALL', ...new Set(TARGETS.map(t => t.layer))];
  document.getElementById('layer-filters').innerHTML = layers.map(l => `
    <button class="filter-chip ${{l===currentLayerFilter?'active':''}}" onclick="currentLayerFilter='${{l}}';renderMatrix()">${{l}}</button>
  `).join('');

  const rows = TARGETS.filter(t => currentLayerFilter === 'ALL' || t.layer === currentLayerFilter);
  document.getElementById('matrix-tbody').innerHTML = rows.map(t => {{
    const dm = t.dynamic_matrix || {{}};
    const sc = (t.radar_score || {{}}).overall ?? 0;
    return `<tr>
      <td><strong>${{esc(t.display_name)}}</strong><div style="font-size:11px;color:var(--muted)">${{esc(t.chain_env)}}</div></td>
      <td><span class="pill pill-info">${{esc(t.layer)}}</span></td>
      <td style="font-size:12px;">${{esc(t.paradigm)}}</td>
      <td>${{boolPill(dm.blocks_send)}}</td>
      <td>${{boolPill(dm.blocks_receive)}}</td>
      <td>${{boolPill(dm.blocks_preapproved_transferFrom)}}</td>
      <td>${{boolPill(dm.blocks_wrapper_escape)}}</td>
      <td>${{boolPill(dm.blocks_amm_lp_escape)}}</td>
      <td>${{boolPill(dm.blocks_same_block_pga_escape)}}</td>
      <td>${{boolPill(dm.supports_remediation, '支持清退', '无清退')}}</td>
      <td>${{t.normal_transfer_gas ? t.normal_transfer_gas.toLocaleString() : '—'}}</td>
      <td><span class="score-bar"><span class="score-fill" style="width:${{sc}}%"></span></span><strong>${{sc}}</strong></td>
    </tr>`;
  }}).join('');

  const sorted = [...TARGETS].sort((a,b) => ((b.radar_score||{{}}).overall||0) - ((a.radar_score||{{}}).overall||0));
  document.getElementById('ranking-bars').innerHTML = sorted.slice(0, 10).map(t => {{
    const sc = (t.radar_score||{{}}).overall || 0;
    return `<div style="margin-bottom:9px;font-size:12.5px;">
      <div style="display:flex;justify-content:space-between;margin-bottom:3px;">
        <span>${{esc(t.display_name)}}</span><strong>${{sc}}</strong>
      </div>
      <div style="height:7px;background:#1e293b;border-radius:99px;overflow:hidden;">
        <div style="height:100%;width:${{sc}}%;background:linear-gradient(90deg,#38bdf8,#34d399);"></div>
      </div>
    </div>`;
  }}).join('');
}}

let selectedRadarIds = [];
function initRadar() {{
  const defaults = ['ethereum-usdt', 'circle-usdc-v2', 'erc3643-trex', 'hkchain-l1-ordering'];
  selectedRadarIds = TARGETS.filter(t => defaults.includes(t.target_id)).map(t => t.target_id);
  if (selectedRadarIds.length === 0 && TARGETS.length > 0) selectedRadarIds = TARGETS.slice(0, 3).map(t => t.target_id);
  drawRadarControls();
  drawRadarSVG();
}}

function drawRadarControls() {{
  document.getElementById('radar-selectors').innerHTML = TARGETS.map(t => {{
    const checked = selectedRadarIds.includes(t.target_id) ? 'checked' : '';
    return `<label><input type="checkbox" value="${{esc(t.target_id)}}" ${{checked}} onchange="toggleRadarTarget(this)"/> ${{esc(t.display_name)}}</label>`;
  }}).join('');
}}

function toggleRadarTarget(cb) {{
  if (cb.checked) {{
    if (selectedRadarIds.length >= 5) {{ cb.checked = false; return; }}
    selectedRadarIds.push(cb.value);
  }} else {{
    selectedRadarIds = selectedRadarIds.filter(x => x !== cb.value);
  }}
  drawRadarSVG();
}}

function drawRadarSVG() {{
  const dims = [
    ['directional_completeness', '全向收发/代扣完备度'],
    ['defi_composability_resistance', '防 Wrapper/LP 绕过'],
    ['relay_forwarding_resistance', '防合约中继绕过'],
    ['same_block_race_immunity', '防同块抢跑免疫'],
    ['remediation_capability', '资金清退恢复力'],
    ['gas_and_ux_efficiency', '低 Gas 与正常可用性']
  ];
  const palette = ['#38bdf8', '#f87171', '#34d399', '#fbbf24', '#a78bfa'];
  const cx = 210, cy = 165, R = 115;
  let svg = `<svg width="420" height="350" viewBox="0 0 420 350">`;
  for (let lv = 20; lv <= 100; lv += 20) {{
    const r = R * (lv / 100);
    const pts = dims.map((_, i) => {{
      const a = -Math.PI/2 + (2 * Math.PI * i / dims.length);
      return `${{(cx + r*Math.cos(a)).toFixed(1)}},${{(cy + r*Math.sin(a)).toFixed(1)}}`;
    }}).join(' ');
    svg += `<polygon points="${{pts}}" fill="none" stroke="#334155" stroke-width="1"/>`;
  }}
  dims.forEach((d, i) => {{
    const a = -Math.PI/2 + (2 * Math.PI * i / dims.length);
    const x2 = cx + R * Math.cos(a), y2 = cy + R * Math.sin(a);
    const lx = cx + (R + 26) * Math.cos(a), ly = cy + (R + 20) * Math.sin(a);
    svg += `<line x1="${{cx}}" y1="${{cy}}" x2="${{x2.toFixed(1)}}" y2="${{y2.toFixed(1)}}" stroke="#334155"/>`;
    svg += `<text x="${{lx.toFixed(1)}}" y="${{ly.toFixed(1)}}" fill="#cbd5e1" font-size="11" text-anchor="middle" dominant-baseline="middle">${{d[1]}}</text>`;
  }});

  const chosen = TARGETS.filter(t => selectedRadarIds.includes(t.target_id));
  chosen.forEach((t, idx) => {{
    const color = palette[idx % palette.length];
    const rs = t.radar_score || {{}};
    const pts = dims.map((d, i) => {{
      const val = Math.max(4, Number(rs[d[0]] || 0));
      const r = R * (val / 100);
      const a = -Math.PI/2 + (2 * Math.PI * i / dims.length);
      return `${{(cx + r*Math.cos(a)).toFixed(1)}},${{(cy + r*Math.sin(a)).toFixed(1)}}`;
    }}).join(' ');
    svg += `<polygon points="${{pts}}" fill="${{color}}" fill-opacity="0.16" stroke="${{color}}" stroke-width="2.2"/>`;
    svg += `<rect x="${{14 + idx*82}}" y="328" width="10" height="10" rx="2" fill="${{color}}"/>`;
    svg += `<text x="${{28 + idx*82}}" y="337" fill="#e2e8f0" font-size="10">${{esc(t.display_name.slice(0,10))}}</text>`;
  }});
  svg += `</svg>`;
  document.getElementById('radar-svg-box').innerHTML = svg;
}}

function renderPoCs() {{
  if (POCS.length === 0) {{
    document.getElementById('poc-list').innerHTML = '<p style="color:var(--muted)">暂无绕过 PoC。</p>';
    return;
  }}
  document.getElementById('poc-list').innerHTML = POCS.map((p, idx) => `
    <div class="poc-card ${{esc(p.severity)}} ${{idx < 3 ? 'open' : ''}}" onclick="this.classList.toggle('open')">
      <div class="poc-header">
        <div>
          <span class="pill ${{p.severity==='CRITICAL'||p.severity==='HIGH'?'pill-bad':'pill-warn'}}">${{esc(p.severity)}}</span>
          <strong style="margin-left:8px;font-size:14.5px;">${{esc(p.title)}}</strong>
          <span style="color:var(--muted);font-size:12px;margin-left:8px;">[${{esc(p.target_id)}} · ${{esc(p.vulnerability_type)}}]</span>
        </div>
        <div style="font-size:12px;color:var(--accent);">展开/收起交易轨迹 ▾</div>
      </div>
      <div style="font-size:13px;color:#cbd5e1;margin-top:8px;">${{esc(p.summary)}}</div>
      <div class="poc-steps" onclick="event.stopPropagation()">
        <div style="font-size:12px;color:var(--muted);margin-bottom:6px;">复现命令：</div>
        <pre class="cmd">${{esc(p.replay_command)}}</pre>
        <table>
          <thead><tr><th>#</th><th>执行角色</th><th>调用动作</th><th>结果状态</th><th>Gas</th><th>交易哈希 / 详情</th></tr></thead>
          <tbody>
            ${{(p.steps||[]).map(s => `<tr>
              <td>${{s.step}}</td>
              <td><code>${{esc(s.actor)}}</code></td>
              <td><code>${{esc(s.action)}}</code></td>
              <td>${{s.reverted ? '<span class="pill pill-warn">Reverted</span>' : '<span class="pill pill-ok">Executed</span>'}}</td>
              <td>${{s.gas_used || '—'}}</td>
              <td style="font-size:12px;">${{s.tx_hash ? '<code>'+esc(s.tx_hash.slice(0,18))+'…</code> ' : ''}}${{esc(s.detail)}}</td>
            </tr>`).join('')}}
          </tbody>
        </table>
      </div>
    </div>
  `).join('');
}}

function fmtEntryCov(ec) {{
  if (!ec) return '<span style="color:var(--muted)">—</span>';
  const tags = [];
  if (ec.checks_msg_sender) tags.push('sender');
  if (ec.checks_from) tags.push('from');
  if (ec.checks_to) tags.push('to');
  if (ec.checks_identity_whitelist) tags.push('whitelist');
  if (ec.checks_contract_receiver) tags.push('no-unapproved-contract');
  if (ec.checks_when_not_paused) tags.push('pause');
  if (ec.uses_tx_origin) tags.push('<b style="color:#f87171">tx.origin!</b>');
  return tags.length ? tags.join(' + ') : '<span class="pill pill-bad">无角色阻断</span>';
}}

function renderStatic() {{
  const evmTargets = TARGETS.filter(t => t.static_report);
  const allAlerts = [];
  document.getElementById('static-tbody').innerHTML = evmTargets.map(t => {{
    const sr = t.static_report;
    const covMap = Object.fromEntries((sr.entry_coverage||[]).map(c => [c.function, c]));
    (sr.static_alerts||[]).forEach(a => allAlerts.push({{target: t.display_name, ...a}}));
    const vars = [...(sr.blacklist_vars||[]), ...(sr.whitelist_vars||[]), ...(sr.pause_vars||[])];
    const fns = [...(sr.admin_freeze_fns||[]), ...(sr.remediation_fns||[])];
    return `<tr>
      <td><strong>${{esc(t.display_name)}}</strong></td>
      <td style="font-size:12px;">${{esc(sr.source_origin)}}</td>
      <td><code>${{esc(vars.join(', ') || 'none')}}</code></td>
      <td><code>${{esc(fns.join(', ') || 'none')}}</code></td>
      <td style="font-size:12px;">${{fmtEntryCov(covMap.transfer)}}</td>
      <td style="font-size:12px;">${{fmtEntryCov(covMap.transferFrom)}}</td>
      <td style="font-size:12px;">${{fmtEntryCov(covMap.approve)}}</td>
      <td><span class="pill ${{(sr.static_alerts||[]).length ? 'pill-warn' : 'pill-ok'}}">${{(sr.static_alerts||[]).length}} 项</span></td>
    </tr>`;
  }}).join('');

  document.getElementById('static-alerts-box').innerHTML = allAlerts.map(a => `
    <div style="padding:10px 14px;border-bottom:1px solid var(--border);font-size:13px;">
      <span class="pill ${{a.severity==='CRITICAL'||a.severity==='HIGH'?'pill-bad':'pill-warn'}}">${{esc(a.severity)}}</span>
      <strong style="margin-left:8px;">[${{esc(a.target)}}] ${{esc(a.title || a.code)}}</strong>：
      <span style="color:#cbd5e1">${{esc(a.detail)}}</span>
    </div>
  `).join('');
}}

function renderForensics() {{
  const byToken = FORENSICS.by_token || [];
  const kpis = [
    {{ label: '采样真实冻结事件总数', val: FORENSICS.total_events || 0, sub: '100% 真实以太坊主网区块与回执核验' }},
    {{ label: '冻结前/同块抢先撤离事件', val: FORENSICS.pre_or_same_block_escape_events || 0, sub: '含同区块 txIndex 排在冻结前及前 20 块抢跑转出' }},
    {{ label: '拉黑后仍发生入账泄漏地址数', val: FORENSICS.post_freeze_incoming_affected_events || 0, sub: '全部集中于单向黑名单设计的 USDT' }},
    {{ label: '事后清退销毁 (Wipe/Destroy) 事件', val: FORENSICS.remediated_events || 0, sub: 'USDT DestroyedBlackFunds 链上扣划统计' }},
  ];
  document.getElementById('forensics-kpis').innerHTML = kpis.map(k => `
    <div class="kpi-card">
      <div class="kpi-label">${{esc(k.label)}}</div>
      <div class="kpi-val">${{esc(k.val)}}</div>
      <div class="kpi-sub">${{esc(k.sub)}}</div>
    </div>
  `).join('');

  document.getElementById('forensics-token-table').innerHTML = `<table>
    <thead><tr><th>主网代币</th><th>冻结事件样本</th><th>同块/前20块抢跑笔数</th><th>抢跑撤离总额 (USD)</th><th>拉黑后误转入笔数</th><th>拉黑后锁死入账 (USD)</th><th>链上销毁清退数</th></tr></thead>
    <tbody>
      ${{byToken.map(r => `<tr>
        <td><strong>${{esc(r.token)}}</strong></td>
        <td>${{r.events}}</td>
        <td>${{r.escape_tx_count}}</td>
        <td>$${{Number(r.escape_usd || 0).toLocaleString(undefined, {{maximumFractionDigits:2}})}}</td>
        <td>${{r.post_freeze_in_tx_count > 0 ? '<span class="pill pill-bad">'+r.post_freeze_in_tx_count+' 笔</span>' : '<span class="pill pill-ok">0 笔</span>'}}</td>
        <td>$${{Number(r.post_freeze_in_usd || 0).toLocaleString(undefined, {{maximumFractionDigits:2}})}}</td>
        <td>${{r.destroyed_count ?? 0}}</td>
      </tr>`).join('')}}
    </tbody>
  </table>`;

  const maxVal = Math.max(1, ...byToken.map(r => Math.max(Number(r.escape_usd||0), Number(r.post_freeze_in_usd||0))));
  document.getElementById('forensics-chart-box').innerHTML = byToken.map(r => {{
    const wEsc = Math.min(100, (Number(r.escape_usd||0) / maxVal) * 100);
    const wTrap = Math.min(100, (Number(r.post_freeze_in_usd||0) / maxVal) * 100);
    return `<div style="margin-bottom:16px;font-size:13px;">
      <div style="font-weight:700;margin-bottom:4px;">${{esc(r.token)}}</div>
      <div style="margin-bottom:4px;">
        <span style="display:inline-block;width:140px;color:var(--muted);">临块/同块抢先撤离:</span>
        <span style="display:inline-block;width:52%;height:10px;background:#1e293b;border-radius:4px;vertical-align:middle;">
          <span style="display:block;height:100%;width:${{wEsc}}%;background:#fbbf24;border-radius:4px;"></span>
        </span>
        <strong style="margin-left:6px;">$${{Number(r.escape_usd||0).toLocaleString(undefined,{{maximumFractionDigits:0}})}}</strong>
      </div>
      <div>
        <span style="display:inline-block;width:140px;color:var(--muted);">拉黑后误转入锁死:</span>
        <span style="display:inline-block;width:52%;height:10px;background:#1e293b;border-radius:4px;vertical-align:middle;">
          <span style="display:block;height:100%;width:${{wTrap}}%;background:#f87171;border-radius:4px;"></span>
        </span>
        <strong style="margin-left:6px;">$${{Number(r.post_freeze_in_usd||0).toLocaleString(undefined,{{maximumFractionDigits:0}})}}</strong>
      </div>
    </div>`;
  }}).join('');

  const cases = FORENSICS.notable_cases || [];
  document.getElementById('forensics-cases-tbody').innerHTML = cases.map(c => `<tr>
    <td><strong>${{esc(c.token)}}</strong></td>
    <td><span class="pill ${{c.category.includes('泄漏')||c.category.includes('锁死')?'pill-bad':'pill-warn'}}">${{esc(c.category)}}</span></td>
    <td><code>${{esc(c.target.slice(0,10))}}…${{esc(c.target.slice(-6))}}</code></td>
    <td>#${{c.freeze_block}} (idx ${{c.freeze_tx_index}})</td>
    <td><a href="https://etherscan.io/tx/${{esc(c.freeze_tx_hash)}}" target="_blank"><code>${{esc(c.freeze_tx_hash.slice(0,14))}}…</code></a></td>
    <td>#${{c.transfer_block}} (idx ${{c.transfer_tx_index}})</td>
    <td><strong>$${{Number(c.amount_usd || 0).toLocaleString(undefined, {{maximumFractionDigits:2}})}}</strong></td>
    <td style="font-size:12px;color:#cbd5e1;">${{esc(c.note)}}</td>
  </tr>`).join('');
}}

renderOverview();
renderMatrix();
initRadar();
renderPoCs();
renderStatic();
renderForensics();
</script>
</body>
</html>
"""
    out.write_text(doc, encoding="utf-8")
    return out
