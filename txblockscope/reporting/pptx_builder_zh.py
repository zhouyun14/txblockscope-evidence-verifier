"""Generates an editable 14-slide widescreen Chinese defense presentation PPTX with speaker notes."""
from __future__ import annotations

from pathlib import Path
from typing import Any, Dict, List

from pptx import Presentation
from pptx.dml.color import RGBColor
from pptx.enum.shapes import MSO_SHAPE
from pptx.enum.text import PP_ALIGN
from pptx.util import Inches, Pt


FONT_NAME = "Microsoft YaHei"
C_BG = RGBColor(11, 17, 32)
C_PANEL = RGBColor(22, 32, 54)
C_NAVY = RGBColor(15, 41, 66)
C_ACCENT = RGBColor(56, 189, 248)
C_GREEN = RGBColor(52, 211, 153)
C_AMBER = RGBColor(251, 191, 36)
C_RED = RGBColor(248, 113, 113)
C_WHITE = RGBColor(241, 245, 249)
C_MUTED = RGBColor(148, 163, 184)


def _set_slide_bg(slide, color=C_BG):
    bg = slide.background
    fill = bg.fill
    fill.solid()
    fill.fore_color.rgb = color


def _add_header(slide, tag: str, title: str, page_no: str):
    bar = slide.shapes.add_shape(MSO_SHAPE.RECTANGLE, Inches(0), Inches(0), Inches(13.333), Inches(0.08))
    bar.fill.solid()
    bar.fill.fore_color.rgb = C_ACCENT
    bar.line.fill.background()

    tb = slide.shapes.add_textbox(Inches(0.6), Inches(0.25), Inches(10.5), Inches(0.95))
    tf = tb.text_frame
    tf.word_wrap = True
    p0 = tf.paragraphs[0]
    p0.text = f"MSBD5017 · P13 · {tag}"
    p0.font.name = FONT_NAME
    p0.font.size = Pt(11)
    p0.font.bold = True
    p0.font.color.rgb = C_ACCENT

    p1 = tf.add_paragraph()
    p1.text = title
    p1.font.name = FONT_NAME
    p1.font.size = Pt(24)
    p1.font.bold = True
    p1.font.color.rgb = C_WHITE

    pg = slide.shapes.add_textbox(Inches(11.6), Inches(0.32), Inches(1.2), Inches(0.4))
    pgf = pg.text_frame.paragraphs[0]
    pgf.alignment = PP_ALIGN.RIGHT
    pgf.text = page_no
    pgf.font.name = FONT_NAME
    pgf.font.size = Pt(11)
    pgf.font.color.rgb = C_MUTED


def _add_bullets_card(slide, x: float, y: float, w: float, h: float, heading: str, bullets: List[str], accent=C_ACCENT):
    card = slide.shapes.add_shape(MSO_SHAPE.ROUNDED_RECTANGLE, Inches(x), Inches(y), Inches(w), Inches(h))
    card.fill.solid()
    card.fill.fore_color.rgb = C_PANEL
    card.line.color.rgb = accent
    card.line.width = Pt(1.2)

    tb = slide.shapes.add_textbox(Inches(x + 0.22), Inches(y + 0.16), Inches(w - 0.44), Inches(h - 0.3))
    tf = tb.text_frame
    tf.word_wrap = True
    ph = tf.paragraphs[0]
    ph.text = heading
    ph.font.name = FONT_NAME
    ph.font.size = Pt(15)
    ph.font.bold = True
    ph.font.color.rgb = accent

    for b in bullets:
        p = tf.add_paragraph()
        p.text = f"• {b}"
        p.space_before = Pt(6)
        p.font.name = FONT_NAME
        p.font.size = Pt(12.5)
        p.font.color.rgb = C_WHITE


def _add_table(slide, x: float, y: float, w: float, h: float, headers: List[str], rows: List[List[str]]):
    shape = slide.shapes.add_table(len(rows) + 1, len(headers), Inches(x), Inches(y), Inches(w), Inches(h))
    tbl = shape.table
    for c_idx, head in enumerate(headers):
        cell = tbl.cell(0, c_idx)
        cell.fill.solid()
        cell.fill.fore_color.rgb = C_NAVY
        p = cell.text_frame.paragraphs[0]
        p.text = str(head)
        p.font.name = FONT_NAME
        p.font.size = Pt(10.5)
        p.font.bold = True
        p.font.color.rgb = C_ACCENT

    for r_idx, row in enumerate(rows):
        for c_idx, val in enumerate(row):
            cell = tbl.cell(r_idx + 1, c_idx)
            cell.fill.solid()
            cell.fill.fore_color.rgb = RGBColor(19, 28, 46) if r_idx % 2 == 0 else RGBColor(26, 38, 62)
            p = cell.text_frame.paragraphs[0]
            p.text = str(val)
            p.font.name = FONT_NAME
            p.font.size = Pt(10)
            sval = str(val)
            if "绕过" in sval or "漏拦" in sval or "逃逸" in sval:
                p.font.color.rgb = C_RED
            elif "拦截" in sval or "免疫" in sval or "0%" in sval:
                p.font.color.rgb = C_GREEN
            else:
                p.font.color.rgb = C_WHITE


def generate_chinese_pptx(bundle: Dict[str, Any], output_pptx: Path | str) -> Path:
    out = Path(output_pptx)
    out.parent.mkdir(parents=True, exist_ok=True)

    prs = Presentation()
    prs.slide_width = Inches(13.333)
    prs.slide_height = Inches(7.5)
    blank = prs.slide_layouts[6]

    targets = bundle.get("targets") or []
    pocs = bundle.get("all_pocs") or []
    forensics = bundle.get("forensics") or {}
    f_total = forensics.get("total_events", 0)
    f_trapped = forensics.get("total_post_freeze_trapped_usd", 0.0)
    f_escape = forensics.get("total_pre_or_same_block_escape_usd", 0.0)

    # Slide 1: Cover
    s1 = prs.slides.add_slide(blank)
    _set_slide_bg(s1)
    _add_bullets_card(
        s1, 0.9, 1.3, 11.5, 4.9,
        "MSBD5017 · P13 期末项目汇报",
        [
            "题目：区块链交易阻止机制全栈分析与自动化绕过探测平台（TxBlockScope）",
            "汇报人：Zhou Yun",
            f"核心工作：4 层+跨链阻断分类学 ｜ {len(targets)} 种真实合约与多链机制评测 ｜ {len(pocs)} 个自动绕过 PoC ｜ 主网 {f_total} 起冻结取证",
            "交付形式：一键 CLI 工具 + 离线交互式 HTML 分析台 + 12 页中文研究报告",
        ],
    )
    s1.notes_slide.notes_text_frame.text = "开场直击痛点：区块链上的冻结与阻止交易远不止写一个黑名单 mapping，不同层级的机制在同块抢跑、预授权代扣与 DeFi 组合性下存在系统性绕过。"

    # Slide 2: Motivation
    s2 = prs.slides.add_slide(blank)
    _set_slide_bg(s2)
    _add_header(s2, "研究动机", "为什么现实中的链上阻止交易机制频繁失效？", "02 / 12")
    _add_bullets_card(s2, 0.6, 1.4, 5.9, 5.4, "四大现实失效现象", [
        "单向漏检黑洞：Legacy USDT 只拦转出不拦转入，被拉黑地址沦为外部误汇款锁死黑洞。",
        "预授权残留后门：部分合约冻结后未锁死 transferFrom 或误用 tx.origin，共犯一键搬空。",
        "DeFi 组合性逃逸：提前将 USDC/PYUSD 包装为 wToken 或 LP 份额，拉黑后仍能 100% 变现。",
        "同块 PGA 竞价抢跑：监控到冻结交易后提高优先费，在同一区块抢先完成资产撤离。",
    ], C_RED)
    _add_bullets_card(s2, 6.8, 1.4, 5.9, 5.4, "本项目解决的核心问题", [
        "RQ1（系统分类）：从 L0 准入到跨链凭证，不同阻止方式的边界与代价是什么？",
        "RQ2（自动化探测）：能否输入任意代币合约，自动扫描控制流并在沙盒跑出真实绕过 PoC？",
        "RQ3（主网实证）：上述抢跑与入账泄漏在以太坊主网真实制裁事件中究竟发生了多少？",
    ], C_ACCENT)

    # Slide 3: 4-Layer Taxonomy
    s3 = prs.slides.add_slide(blank)
    _set_slide_bg(s3)
    _add_header(s3, "理论框架", "区块链阻止交易的「四层 + 跨链」统一分类学", "03 / 12")
    _add_table(s3, 0.6, 1.45, 12.1, 5.3,
        ["阻断层级", "执行位置", "本项目评测代表", "核心优势", "主要逃逸风险"],
        [
            ["L0 传播与准入层", "Mempool CheckTx / RPC", "HKChain AnteHandler", "入池前零 Gas 拒止", "公共网络可换非审查节点打包"],
            ["L1 共识排序层", "出块 PrepareProposal", "HKChain 制裁更新优先排序", "彻底消除同块抢跑逃逸", "需共识层规则改造权限"],
            ["L2 协议原生层", "链状态机内置资产指令", "HKChain Precompile / Solana / XRPL", "指令级高性能账户冻结", "XRPL 个人冻结不拦收款；跨桥失效"],
            ["L3 智能合约层", "ERC-20 黑名单 / ERC-3643 白名单", "USDT / USDC / PYUSD / PAXG / T-REX", "无需改链，生态兼容性强", "黑名单易遭 Wrapper/LP 绕过与抢跑"],
            ["跨链映射层", "源链托管 + 目的链映射凭证", "ICS-20 IBC / OP Standard Bridge", "延伸资产跨链合规边界", "同步时差窗口内二级凭证转手逃逸"],
        ]
    )

    # Slide 4: TxBlockScope Architecture
    s4 = prs.slides.add_slide(blank)
    _set_slide_bg(s4)
    _add_header(s4, "工具设计", "TxBlockScope：静态引导动态绕过探测架构", "04 / 12")
    _add_bullets_card(s4, 0.6, 1.45, 3.8, 5.3, "1. 三模输入引擎", [
        "内置 11 个 EVM 合约 + 6 个多链协议基准",
        "支持任意外部 .sol 源码实时编译探测",
        "支持以太坊主网合约地址 Anvil Fork 在线实测",
    ], C_ACCENT)
    _add_bullets_card(s4, 4.7, 1.45, 3.9, 5.3, "2. 静态控制流引导", [
        "跨 Solidity 0.4–0.8 继承与 Modifier 展开",
        "自动识别 addBlackList / blacklist / freeze / wipe 等管理接口",
        "生成 transfer / transferFrom / approve 三元角色漏检假设",
    ], C_GREEN)
    _add_bullets_card(s4, 8.9, 1.45, 3.8, 5.3, "3. 六大动态探针与 PoC", [
        "P1 全向收发与预授权代扣探针",
        "P2 Wrapper 包装 & P3 AMM LP 逃逸探针",
        "P4 合约中继 & P5 同块 PGA 抢跑 & P6 清退",
        "自动输出真实交易哈希 PoC 与六维评分",
    ], C_AMBER)

    # Slide 5: Static Scanner Results
    s5 = prs.slides.add_slide(blank)
    _set_slide_bg(s5)
    _add_header(s5, "静态扫描", "主流稳定币真实源码控制流与入口漏检对比", "05 / 12")
    s_rows = []
    for t in [x for x in targets if x.get("static_report")][:8]:
        sr = t["static_report"]
        s_rows.append([
            t["display_name"][:22],
            sr.get("paradigm", "")[:22],
            ",".join((sr.get("admin_freeze_fns") or [])[:2]) or "无",
            ",".join((sr.get("remediation_fns") or [])[:1]) or "无",
            f"{len(sr.get('static_alerts') or [])} 项告警",
        ])
    _add_table(s5, 0.6, 1.45, 12.1, 5.3, ["目标合约", "静态识别范式", "冻结接口", "事后清退接口", "静态扫描告警"], s_rows)

    # Slide 6: Directional & Allowance Bypasses
    s6 = prs.slides.add_slide(blank)
    _set_slide_bg(s6)
    _add_header(s6, "动态发现一", "方向性不对称缺陷与预授权残留代扣绕过", "06 / 12")
    _add_bullets_card(s6, 0.6, 1.45, 5.9, 5.3, "镜像单向缺陷：USDT vs CourseToken", [
        "Tether USDT：仅查 !isBlackListed[msg.sender]，冻结后转出被拒，但外部向其转入完全放行，资金锁死。",
        "CourseToken：仅查 !blocked[to]，冻结后无法收款，但已持币的目标账户仍能 100% 转出逃逸。",
    ], C_AMBER)
    _add_bullets_card(s6, 6.8, 1.45, 5.9, 5.3, "预授权代扣一键搬空 PoC", [
        "步骤 1：Target 冻结前执行 approve(accomplice, amount)。",
        "步骤 2：管理员执行 blacklist(Target)，Target 直接 transfer 被拦截。",
        "步骤 3：共犯调用 transferFrom(Target, clean, amount)，因漏检 from 或误查 tx.origin 成功搬空全部冻结资产！",
    ], C_RED)

    # Slide 7: DeFi Wrapper & AMM LP Evasion
    s7 = prs.slides.add_slide(blank)
    _set_slide_bg(s7)
    _add_header(s7, "动态发现二", "黑名单的结构性盲区：Wrapper 与 AMM LP 变现绕过", "07 / 12")
    _add_bullets_card(s7, 0.6, 1.45, 6.0, 5.3, "四步无漏洞衍生变现攻击链（USDC / PYUSD 均受影响）", [
        "1. 预埋仓位：冻结前将稳定币存入无许可 Wrapper 或 AMM 池，底层持币人变为池合约。",
        "2. 触发冻结：发行方拉黑 Target，但无法冻结池合约，也无法干预 wToken/LP 账本。",
        "3. 份额转手：Target 将 wToken 或 LP Token 自由转账给干净共犯账户。",
        "4. 合法赎回：共犯向池合约赎回底层稳定币（池与共犯均未拉黑），实现 100% 逃逸！",
    ], C_RED)
    _add_bullets_card(s7, 6.9, 1.45, 5.8, 5.3, "谁能彻底免疫该绕过？", [
        "ERC-3643 (Tokeny T-REX)：采用 ONCHAINID 身份白名单，匿名 Wrapper/AMM 合约未经注册，第一步入金即 Revert（0% 逃逸）。",
        "ContractGuard USD：在转账钩子校验 to.code.length > 0 时必须位于授信合约白名单，兼顾轻量 Gas 与防包装逃逸。",
    ], C_GREEN)

    # Slide 8: Cross-layer & Multi-chain Benchmark
    s8 = prs.slides.add_slide(blank)
    _set_slide_bg(s8)
    _add_header(s8, "跨层与多链对比", "同块 PGA 抢跑对抗与 Solana / XRPL / 跨链桥实测", "08 / 12")
    _add_bullets_card(s8, 0.6, 1.45, 5.9, 5.3, "同块排序权：EVM PGA vs HKChain L1", [
        "标准 EVM：管理员 1 gwei 广播冻结 vs 目标 20 gwei 抢跑，目标排在 txIndex=0 实现 100% 同块逃逸。",
        "HKChain PrepareProposal：协议层强制将已验证制裁更新提至支付交易前，56 组同块竞争后顺位逃逸率 0%。",
    ], C_ACCENT)
    _add_bullets_card(s8, 6.8, 1.45, 5.9, 5.3, "异构公链与跨链桥关键结论", [
        "XRPL TrustLine：Individual Freeze 仍允许收款；Deep Freeze 实现双向彻底冻结。",
        "Solana：Token-2022 DefaultFrozen 提供低成本协议级默认白名单。",
        "IBC / OP 跨链桥：仅拦铸造/赎回会被目的链二级流转绕过，需启用 Continuous 凭证级筛查。",
    ], C_GREEN)

    # Slide 9: Full Ranking Matrix
    s9 = prs.slides.add_slide(blank)
    _set_slide_bg(s9)
    _add_header(s9, "综合评测总榜", "全栈 17 个阻断机制实测矩阵（节选核心代表）", "09 / 12")
    m_rows = []
    for t in sorted(targets, key=lambda x: (x.get("radar_score") or {}).get("overall", 0), reverse=True)[:9]:
        dm = t.get("dynamic_matrix") or {}
        m_rows.append([
            t["display_name"][:22],
            t["layer"].replace("_", " "),
            "拦截" if dm.get("blocks_send") else "漏拦",
            "拦截" if dm.get("blocks_receive") else "漏拦",
            "拦截" if dm.get("blocks_wrapper_escape") else "可绕过",
            "拦截" if dm.get("blocks_same_block_pga_escape") else "可抢跑",
            str((t.get("radar_score") or {}).get("overall", 0)),
        ])
    _add_table(s9, 0.6, 1.45, 12.1, 5.3, ["目标机制", "层级", "禁转出", "禁转入", "防Wrapper", "防同块抢跑", "六维总分"], m_rows)

    # Slide 10: Mainnet Forensics Stats
    s10 = prs.slides.add_slide(blank)
    _set_slide_bg(s10)
    _add_header(s10, "主网真实取证（一）", f"以太坊主网 {f_total} 起真实冻结事件实证统计", "10 / 12")
    f_rows = []
    for r in (forensics.get("by_token") or []):
        f_rows.append([
            r.get("token", ""),
            str(r.get("events", 0)),
            str(r.get("escape_tx_count", 0)),
            f"${float(r.get('escape_usd', 0)):,.2f}",
            str(r.get("post_freeze_in_tx_count", 0)),
            f"${float(r.get('post_freeze_in_usd', 0)):,.2f}",
            str(r.get("destroyed_count", 0)),
        ])
    _add_table(s10, 0.6, 1.45, 12.1, 3.2,
        ["主网稳定币", "采样冻结事件", "临块/同块抢跑笔数", "抢跑撤离金额", "拉黑后误转入笔数", "拉黑后锁死总额", "销毁清退数"],
        f_rows
    )
    _add_bullets_card(s10, 0.6, 4.9, 12.1, 2.0, "主网实证核心印证", [
        f"实验室检出的两类现象在真实主网均大规模存在：累计捕获抢先撤离约 ${f_escape:,.0f}；且仅单向拦截的 USDT 在拉黑后仍发生总计约 ${f_trapped:,.0f} 的外部误转入锁死，而双向拦截的 USDC / PYUSD 拉黑后转入严格为 0 笔！",
    ], C_AMBER)

    # Slide 11: Notable Real Cases
    s11 = prs.slides.add_slide(blank)
    _set_slide_bg(s11)
    _add_header(s11, "主网真实取证（二）", "真实以太坊主网典型案例链上回执核验", "11 / 12")
    c_rows = []
    for c in (forensics.get("notable_cases") or [])[:7]:
        c_rows.append([
            c.get("token", ""),
            c.get("category", ""),
            f"{c.get('target', '')[:10]}…",
            f"#{c.get('freeze_block', '')} (idx {c.get('freeze_tx_index', '')})",
            f"#{c.get('transfer_block', '')} (idx {c.get('transfer_tx_index', '')})",
            f"${float(c.get('amount_usd', 0)):,.2f}",
        ])
    _add_table(s11, 0.6, 1.45, 12.1, 5.3, ["代币", "现象分类", "受限地址", "冻结块与索引", "关联转账块与索引", "真实金额"], c_rows)

    # Slide 12: Conclusion & Demo
    s12 = prs.slides.add_slide(blank)
    _set_slide_bg(s12)
    _add_header(s12, "总结与演示", "合规架构设计准则与一键离线复现", "12 / 12")
    _add_bullets_card(s12, 0.6, 1.45, 5.9, 5.3, "四条工程加固建议", [
        "1. 全入口三元校验：transfer / transferFrom / approve / permit 同时锁死 sender, from, to。",
        "2. 衍生合约准入守卫：采用 ERC-3643 或限制非授信合约地址持币，封堵 Wrapper/LP 变现。",
        "3. 关键风控优先排序：可控定序器/联盟链在 PrepareProposal 层置顶紧急冻结指令。",
        "4. 内置可审计清退机制：提供多签约束的 wipe / forcedTransfer 救济误汇入资金。",
    ], C_GREEN)
    _add_bullets_card(s12, 6.8, 1.45, 5.9, 5.3, "一键演示与离线核验命令", [
        "全栈评测与报告生成：python -m txblockscope run-all",
        "探测自定义合约：python -m txblockscope analyze --sol my_token.sol",
        "主网地址在线 Fork 探测：python -m txblockscope analyze --mainnet-address 0x...",
        "离线 SHA-256 证据审计：python -m txblockscope audit",
    ], C_ACCENT)

    prs.save(str(out))
    return out
