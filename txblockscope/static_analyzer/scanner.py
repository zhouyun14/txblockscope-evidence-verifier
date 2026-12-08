"""Static screening coverage for Solidity sources and EVM contract interfaces."""

from __future__ import annotations

import json
import re
from collections.abc import Collection, Iterator
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

from ..schema import BLOCKING_LAYERS, EntryCoverage, StaticScanReport

__all__ = ["scan_abi", "scan_all_manifest_targets", "scan_file", "scan_solidity_source"]

_LAYER = "L3_CONTRACT"
assert _LAYER in BLOCKING_LAYERS
_ENTRIES = {
    "transfer": ("to",),
    "transferFrom": ("from", "to"),
    "approve": ("to",),
    "permit": ("from", "to"),
    "moduleCheck": ("from", "to"),
}
_CORE_ENTRIES = ("transfer", "transferFrom", "approve", "permit")
_ENTRY_ARITY = {"transfer": 2, "transferFrom": 3, "approve": 2, "moduleCheck": 4}
_AUTHORIZATION_ENTRIES = ("transferWithAuthorization", "receiveWithAuthorization")
_VERIFIED_HEADER = re.compile(
    r"(?m)^[ \t]*//[ \t]*Mainnet Verified Contract:[ \t]*([A-Za-z_$][\w$]*)"
)
_FILE_MARKER = re.compile(r"//[ \t]+--- File:[ \t]+(.+?)[ \t]+---[ \t]*\Z")
_LEXER = re.compile(
    r"""(?P<comment>//[^\r\n]*|/\*[\s\S]*?\*/)|"""
    r"""(?P<string>"(?:\\[\s\S]|[^"\\])*"|'(?:\\[\s\S]|[^'\\])*')|"""
    r"""[A-Za-z_$][\w$]*|[0-9][\w.]*|=>|&&|\|\||[!<>=+\-*/]=|[^\s]"""
)
_IDENT = re.compile(r"[A-Za-z_$][\w$]*\Z")
_BRACKETS = {"(": ")", "[": "]", "{": "}"}
_ATTRIBUTES = {
    "public", "external", "internal", "private", "view", "pure",
    "payable", "nonpayable", "constant", "virtual", "override",
}
_REMEDIATION = {
    "destroyblackfunds", "wipefrozenaddress", "seizefrozenfunds",
    "forcedtransfer", "recoveryaddress", "confiscate", "seize", "wipe",
}
_ARGUMENT_ROLES = {"@sender": "sender", "@from": "from", "@to": "to", "@origin": "origin"}
_TEST_SOURCE, _ARCHIVE_SOURCE, _ACTIVE_SOURCE = range(3)
_ABI_GETTERS = {
    "blacklist_vars": {"isblacklisted", "blacklisted", "isfrozen", "frozen", "blocked"},
    "whitelist_vars": {"identityregistry", "isverified", "approvedcontract", "whitelisted"},
    "pause_vars": {"paused"},
}


@dataclass(frozen=True)
class _Group:
    opening: str
    items: tuple[_Token, ...]


_Token = str | _Group
_Tokens = tuple[_Token, ...]
_Bindings = dict[str, _Tokens]
_Fact = tuple[str, str]


def _source_priority(path: str) -> int:
    parts = path.replace("\\", "/").lower().split("/")
    if "test" in parts or "tests" in parts:
        return _TEST_SOURCE
    return _ARCHIVE_SOURCE if "archive" in parts else _ACTIVE_SOURCE


def _source_sections(source: str, path: str = "") -> Iterator[tuple[int, _Tokens]]:
    priority = _source_priority(path)
    frames: list[tuple[str, list[_Token]]] = [("", [])]
    for match in _LEXER.finditer(source):
        token = match[0]
        if match.lastgroup == "comment":
            if len(frames) == 1 and (marker := _FILE_MARKER.fullmatch(token)):
                yield priority, tuple(frames[0][1])
                frames[0][1].clear()
                priority = _source_priority(marker[1])
            continue
        if token in _BRACKETS:
            frames.append((token, []))
        elif len(frames) > 1 and token == _BRACKETS[frames[-1][0]]:
            opening, items = frames.pop()
            frames[-1][1].append(_Group(opening, tuple(items)))
        else:
            frames[-1][1].append(token)
    yield priority, tuple(frames[0][1])


def _group(token: _Token | None, opening: str) -> bool:
    return isinstance(token, _Group) and token.opening == opening


def _is_identifier(token: _Token) -> bool:
    return isinstance(token, str) and _IDENT.fullmatch(token) is not None


def _split(tokens: _Tokens, separator: str) -> Iterator[_Tokens]:
    begin = 0
    for index, token in enumerate(tokens):
        if token == separator:
            yield tokens[begin:index]
            begin = index + 1
    yield tokens[begin:]


def _declarations(tokens: _Tokens) -> Iterator[tuple[_Tokens, _Group | None]]:
    begin = 0
    for index, token in enumerate(tokens):
        if token == ";" or (_group(token, "{") and tokens[begin] not in ("using", "import")):
            yield tokens[begin:index], token if isinstance(token, _Group) else None
            begin = index + 1


def _params(group: _Group) -> tuple[tuple[str, ...], tuple[_Tokens, ...]]:
    names = []
    types = []
    for parameter in _split(group.items, ","):
        if not parameter:
            continue
        parts = tuple(item for item in parameter if item not in ("calldata", "storage", "memory", "payable"))
        named = len(parts) > 1 and _is_identifier(parts[-1]) and parts[-2] != "."
        names.append(parts[-1] if named else "")
        types.append(tuple(
            item + "256" if item in ("uint", "int") else item for item in (parts[:-1] if named else parts)
        ))
    return tuple(names), tuple(types)


@dataclass(eq=False)
class _Routine:
    owner: str
    name: str
    params: tuple[str, ...]
    attributes: _Tokens
    body: _Tokens
    param_types: tuple[_Tokens, ...]

    @property
    def exposed(self) -> bool:
        return "private" not in self.attributes and "internal" not in self.attributes


@dataclass
class _Contract:
    name: str
    bases: tuple[str, ...]
    abstract: bool
    source_priority: int
    functions: list[_Routine] = field(default_factory=list)
    modifiers: list[_Routine] = field(default_factory=list)
    state: dict[str, str] = field(default_factory=dict)


def _policy_kind(name: str) -> str:
    name = name.lower().replace("_", "")
    if any(part in name for part in ("blacklist", "denylist", "blocklist", "sanction")) or (
        name in {"blocked", "isblocked", "restricted", "isrestricted"}
        or any(part in name for part in ("frozen", "freeze"))
    ):
        return "blacklist"
    if "contract" in name and any(part in name for part in ("approv", "allow", "whitelist")):
        return "contract"
    if any(part in name for part in ("whitelist", "allowlist", "identityregistry")):
        return "identity"
    if name in {"pause", "paused", "ispaused", "pauseflag"} or name.endswith("paused"):
        return "pause"
    return ""


def _state_kind(header: _Tokens) -> tuple[str, str] | None:
    declaration = next(_split(header, "="))
    if len(declaration) < 2 or not _is_identifier(declaration[-1]):
        return None
    name = declaration[-1]
    if declaration[0] == "mapping" and _group(declaration[1], "("):
        key_type, *values = _split(declaration[1].items, "=>")
        if key_type and key_type[0] == "address" and len(values) == 1:
            kind = _policy_kind(name)
            if kind in {"blacklist", "identity", "contract"}:
                return name, kind
    if declaration[0] == "bool" and _policy_kind(name) == "pause":
        return name, "pause"
    if _is_identifier(declaration[0]) and "identityregistry" in declaration[0].lower():
        return name, "identity"
    return None


def _parse_contracts(sections: Collection[tuple[int, _Tokens]]) -> dict[str, _Contract]:
    contracts = {}
    for priority, tokens in sections:
        _parse_section(tokens, priority, contracts)
    return contracts


def _parse_section(tokens: _Tokens, priority: int, contracts: dict[str, _Contract]) -> None:
    for header, body in _declarations(tokens):
        if not body or not header:
            continue
        abstract = header[0] == "abstract"
        if abstract:
            header = header[1:]
        if len(header) < 2 or header[0] != "contract" or not _is_identifier(header[1]):
            continue
        name = header[1]
        contract_priority = _TEST_SOURCE if name.startswith("Mock") else priority
        if name in contracts and contracts[name].source_priority > contract_priority:
            continue
        bases = tuple(base[0] for base in _split(header[3:], ",") if base)
        contract = _Contract(name, bases, abstract, contract_priority)
        for member, block in _declarations(body.items):
            if not member:
                continue
            if member[0] in {"function", "modifier"}:
                if block is None or len(member) < 2 or not _is_identifier(member[1]):
                    continue
                if _group(member[2] if len(member) > 2 else None, "("):
                    params, param_types = _params(member[2])
                    attributes = member[3:]
                else:
                    params, param_types, attributes = (), (), member[2:]
                routine = _Routine(name, member[1], params, attributes, block.items, param_types)
                routines = contract.functions if member[0] == "function" else contract.modifiers
                routines.append(routine)
            elif block is None and (state := _state_kind(member)):
                contract.state[state[0]] = state[1]
        # Some flattened bundles repeat dependencies from earlier compiler units.
        contracts[name] = contract


def _lineage(contracts: dict[str, _Contract], name: str) -> list[str]:
    """Linearize known bases using Solidity's right-to-left precedence."""
    cache: dict[str, list[str]] = {}

    def visit(current: str, seen: frozenset[str]) -> list[str]:
        if current not in contracts or current in seen:
            return []
        if current in cache:
            return cache[current]
        bases = [base for base in reversed(contracts[current].bases) if base in contracts]
        inherited = [visit(base, seen | {current}).copy() for base in bases]
        inherited.append(bases)
        order = [current]
        while sequences := [items for items in inherited if items]:
            head = next(
                (items[0] for items in sequences if all(items[0] not in other[1:] for other in sequences)),
                sequences[0][0],  # A partial or mixed flattened source may omit compiler context.
            )
            if head not in order:
                order.append(head)
            for items in sequences:
                if items[0] == head:
                    items.pop(0)
        cache[current] = order
        return order

    return visit(name, frozenset())


def _strip_group(tokens: _Tokens) -> _Tokens:
    while len(tokens) == 1 and _group(tokens[0], "("):
        tokens = tokens[0].items
    return tokens


def _resolve(tokens: _Tokens, bindings: _Bindings) -> _Tokens:
    if tokens in (("msg", ".", "sender"), ("_msgSender", _Group("(", ()))):
        return ("@sender",)
    if tokens == ("tx", ".", "origin"):
        return ("@origin",)
    resolved = []
    for index, item in enumerate(tokens):
        previous = tokens[index - 1] if index else None
        following = tokens[index + 1] if index + 1 < len(tokens) else None
        if isinstance(item, _Group):
            resolved.append(_Group(item.opening, _resolve(item.items, bindings)))
        elif item in bindings and previous != "." and not _group(following, "("):
            value = bindings[item]
            resolved.extend(value if len(value) == 1 else (_Group("(", value),))
        else:
            resolved.append(item)
    return tuple(resolved)


def _role(tokens: _Tokens, bindings: _Bindings) -> str:
    items = _strip_group(_resolve(_strip_group(tokens), bindings))
    if items and isinstance(items[0], str):
        if len(items) == 1 or (len(items) == 2 and _group(items[1], "[")):
            return _ARGUMENT_ROLES.get(items[0], "")
    return ""


def _references(tokens: _Tokens) -> Iterator[tuple[str, str, _Group]]:
    for index, token in enumerate(tokens[:-1]):
        group = tokens[index + 1]
        if _is_identifier(token) and isinstance(group, _Group) and group.opening in {"(", "["}:
            receiver = tokens[index - 2] if index > 1 and tokens[index - 1] == "." else ""
            yield receiver, token, group
    for token in tokens:
        if isinstance(token, _Group):
            yield from _references(token.items)


def _statement(tokens: _Tokens, start: int) -> tuple[_Tokens, int]:
    if start >= len(tokens):
        return (), start
    head = tokens[start]
    if _group(head, "{"):
        return (head,), start + 1
    if head in ("if", "for", "while") and start + 1 < len(tokens):
        _, end = _statement(tokens, start + 2)
        if head == "if" and end < len(tokens) and tokens[end] == "else":
            _, end = _statement(tokens, end + 1)
        return tokens[start:end], end
    for end in range(start, len(tokens)):
        if tokens[end] == ";" or _group(tokens[end], "{"):
            return tokens[start:end + 1], end + 1
    return tokens[start:], len(tokens)


def _block(statement: _Tokens) -> _Tokens:
    return statement[0].items if len(statement) == 1 and _group(statement[0], "{") else statement


def _rejects(statement: _Tokens) -> bool:
    terminal = _terminal(statement)
    return terminal[:1] in (("revert",), ("throw",)) or terminal[:2] == ("return", "false")


def _returns(statement: _Tokens) -> bool:
    return _terminal(statement)[:1] == ("return",)


def _terminal(statement: _Tokens) -> _Tokens:
    body = _block(statement)
    index = 0
    while index < len(body):
        part, index = _statement(body, index)
        if part[:1] in (("return",), ("revert",), ("throw",)):
            return part
    return ()


class _Analysis:
    def __init__(self, contracts: dict[str, _Contract], name: str):
        self.contracts = contracts
        self.order = _lineage(contracts, name)
        self.state = {
            symbol: kind
            for owner in reversed(self.order)
            for symbol, kind in contracts[owner].state.items()
        }

    def lookup(
        self, name: str, arity: int, owner: str = "", receiver: str = "", modifier: bool = False
    ) -> _Routine | None:
        if receiver == "super":
            order = self.order[self.order.index(owner) + 1:]
        elif receiver in self.order:
            order = [receiver]
        elif receiver in {"", "this"}:
            order = self.order
        else:
            return None
        for current in order:
            contract = self.contracts[current]
            routines = contract.modifiers if modifier else contract.functions
            matches = [
                item for item in routines
                if item.name == name and len(item.params) == arity
                and ("private" not in item.attributes or current == owner)
            ]
            if matches:
                return matches[0] if len(matches) == 1 else None
        return None

    def entries(self) -> dict[str, list[_Routine]]:
        candidates: dict[str, list[_Routine]] = {}
        for routine in self.public_functions():
            name = routine.name
            arity = len(routine.params)
            if (name == "permit" and arity >= 5) or _ENTRY_ARITY.get(name) == arity:
                candidates.setdefault(name, []).append(routine)
        core = {name: candidates[name] for name in _CORE_ENTRIES if name in candidates}
        return core or {name: candidates[name] for name in ("moduleCheck",) if name in candidates}

    def public_functions(self) -> Iterator[_Routine]:
        seen = set()
        for owner in self.order:
            for routine in self.contracts[owner].functions:
                signature = routine.name, routine.param_types
                if routine.exposed and signature not in seen:
                    seen.add(signature)
                    yield routine

    def invoke(self, routine: _Routine, arguments: tuple[_Tokens, ...], active: frozenset[_Routine]) -> set[_Fact]:
        if routine in active:
            return set()
        active = active | {routine}
        bindings = dict(zip(routine.params, arguments))
        facts = self.walk(routine.body, routine.owner, bindings, active)
        for index, item in enumerate(routine.attributes):
            if item == "returns":
                break
            if not _is_identifier(item) or item in _ATTRIBUTES:
                continue
            following = routine.attributes[index + 1:index + 2]
            arguments = self.arguments(following[0], bindings) if following and _group(following[0], "(") else ()
            modifier = self.lookup(item, len(arguments), routine.owner, modifier=True)
            if modifier:
                modifier_facts = self.invoke(modifier, arguments, active)
                if modifier_facts:
                    facts |= modifier_facts | {("guard", modifier.name)}
        return facts

    @staticmethod
    def arguments(group: _Group, bindings: _Bindings) -> tuple[_Tokens, ...]:
        return tuple(_resolve(part, bindings) for part in _split(group.items, ",") if part)

    def condition(
        self, expression: _Tokens, passes: bool, owner: str, bindings: _Bindings,
        active: frozenset[_Routine],
    ) -> set[_Fact]:
        expression = _strip_group(expression)
        for operator in ("||", "&&"):
            parts = list(_split(expression, operator))
            if len(parts) > 1:
                facts = [self.condition(part, passes, owner, bindings, active) for part in parts]
                if (operator == "&&") == passes:
                    return set().union(*facts)
                common = set.intersection(*facts)
                if any(("origin", "origin") in branch or ("blacklist", "origin") in branch for branch in facts):
                    common.add(("origin", "origin"))
                # A receiver may pass by being an EOA or by appearing on a contract allowlist.
                if any(("eoa", "to") in branch for branch in facts) and any(
                    ("contract", "to") in branch for branch in facts
                ):
                    common.add(("contract", "to"))
                return common
        facts: set[_Fact] = set()
        for index, token in enumerate(expression):
            if token not in ("==", "!="):
                continue
            left, right = expression[:index], expression[index + 1:]
            if left in (("true",), ("false",)):
                left, right = right, left
            if right in (("true",), ("false",)):
                truth = (token == "==") == (right == ("true",))
                return self.condition(left, passes == truth, owner, bindings, active)
            if "origin" in (_role(left, bindings), _role(right, bindings)):
                facts.add(("origin", "origin"))
        if expression[:1] == ("!",):
            return self.condition(expression[1:], not passes, owner, bindings, active)
        if len(expression) == 1 and expression[0] in bindings:
            return self.condition(bindings[expression[0]], passes, owner, {}, active)

        if passes and "maxConfirmationAge" in expression and "confirmationHeight" in expression:
            facts.add(("freshness", "maxConfirmationAge"))
        for receiver, name, group in _references(expression):
            arguments = self.arguments(group, bindings)
            role = _role(arguments[0], {}) if arguments else ""
            kind = self.state.get(name)
            if group.opening == "[" and not receiver:
                # A partial balance may be frozen without freezing the entire address.
                partial_freeze = "frozentoken" in name.lower() and len(expression) > 2
                if kind == "blacklist" and role and (not passes or partial_freeze):
                    facts.add((kind, role))
                elif kind in {"identity", "contract"} and role and passes:
                    facts.add((kind, role))
            elif group.opening == "(":
                predicate = self.lookup(name, len(arguments), owner, receiver)
                if name == "isVerified" and receiver and role and passes:
                    facts.add(("identity", role))
                if not passes and predicate and _policy_kind(name) in {"blacklist", "pause"} and any(
                    part[:1] == ("assembly",) for part in _split(predicate.body, ";")
                ):
                    if role:
                        facts.add(("blacklist", role))
                    elif _policy_kind(name) == "pause":
                        facts.add(("pause", name))
                    facts.add(("guard", predicate.name))
                if predicate and predicate not in active and len(expression) <= 4:
                    returned = next((part[1:] for part in _split(predicate.body, ";") if part[:1] == ("return",)), ())
                    if returned:
                        local = dict(zip(predicate.params, arguments))
                        predicate_facts = self.condition(returned, passes, predicate.owner, local, active | {predicate})
                        if predicate_facts:
                            facts |= predicate_facts | {("guard", predicate.name)}

        if len(expression) == 1 and self.state.get(expression[0]) == "pause" and not passes:
            facts.add(("pause", expression[0]))
        for role, has_code in self.code_tests(expression, bindings):
            if has_code != passes:
                facts.add(("eoa", role))
        return facts

    @staticmethod
    def code_tests(expression: _Tokens, bindings: _Bindings) -> Iterator[tuple[str, bool]]:
        for index in range(1, len(expression)):
            if expression[index:index + 4] == (".", "code", ".", "length"):
                comparison = expression[index + 4:]
                role = _role(expression[:index], bindings)
                if role and comparison in ((">", "0"), ("!=", "0"), (">=", "1"), ("==", "0")):
                    yield role, comparison != ("==", "0")
        for receiver, name, group in _references(expression):
            if name == "isContract":
                argument = group.items or (receiver,)
                if role := _role(argument, bindings):
                    yield role, True

    def walk(self, tokens: _Tokens, owner: str, bindings: _Bindings, active: frozenset[_Routine]) -> set[_Fact]:
        bindings = bindings.copy()
        facts = set()
        index = 0
        while index < len(tokens):
            statement, index = _statement(tokens, index)
            if _group(statement[0], "{"):
                facts |= self.walk(statement[0].items, owner, bindings, active)
                continue
            if statement[0] == "if" and len(statement) > 2 and _group(statement[1], "("):
                condition = statement[1].items
                then, end = _statement(statement, 2)
                alternative = statement[end + 1:] if end < len(statement) else ()
                following, _ = _statement(tokens, index)
                if _rejects(then):
                    facts |= self.condition(condition, False, owner, bindings, active)
                if _rejects(alternative) or (not alternative and _rejects(following) and _returns(then)):
                    facts |= self.condition(condition, True, owner, bindings, active)
                facts |= self.walk(_block(then), owner, bindings, active)
                facts |= self.walk(_block(alternative), owner, bindings, active)
                continue
            if statement[0] == "assembly":
                continue
            if statement[0] in ("for", "while", "unchecked") and _group(statement[-1], "{"):
                facts |= self.walk(statement[-1].items, owner, bindings, active)
                continue
            for receiver, name, group in _references(statement):
                if group.opening != "(" or statement[0] == "emit":
                    continue
                if name in {"require", "assert"} and not receiver:
                    facts |= self.condition(next(_split(group.items, ",")), True, owner, bindings, active)
                    continue
                arguments = self.arguments(group, bindings)
                if helper := self.lookup(name, len(arguments), owner, receiver):
                    helper_facts = self.invoke(helper, arguments, active)
                    if helper_facts:
                        facts |= helper_facts | {("guard", helper.name)}
            # Bind local address and predicate aliases before examining subsequent statements.
            assignment = list(_split(statement[:-1], "="))
            if len(assignment) == 2 and assignment[0] and _is_identifier(assignment[0][-1]):
                alias = assignment[0][-1]
                if alias not in self.state:
                    bindings[alias] = _resolve(assignment[1], bindings)
            if statement[0] in ("return", "revert", "throw"):
                break
        return facts

    def writes_policy(self, routine: _Routine, active: frozenset[_Routine] = frozenset()) -> set[str]:
        if routine in active:
            return set()
        changes = set()
        boolean_params = {name for name, kind in zip(routine.params, routine.param_types) if kind == ("bool",)}
        for part in _nested(routine.body):
            for index, token in enumerate(part[:-1]):
                if not isinstance(token, str) or self.state.get(token) != "blacklist":
                    continue
                if not _group(part[index + 1], "["):
                    continue
                operator = part[index + 2:index + 3]
                if (index and part[index - 1] == "delete") or operator == ("-=",):
                    changes.add("unfreeze")
                elif operator == ("+=",):
                    changes.add("freeze")
                elif operator == ("=",):
                    value = part[index + 3:index + 4]
                    if value in (("true",), ("1",)):
                        changes.add("freeze")
                    if value in (("false",), ("0",)):
                        changes.add("unfreeze")
                    if value and value[0] in boolean_params:
                        changes.update(("freeze", "unfreeze"))
        for receiver, name, group in _references(routine.body):
            if group.opening == "(":
                arity = len(self.arguments(group, {}))
                if helper := self.lookup(name, arity, routine.owner, receiver):
                    changes |= self.writes_policy(helper, active | {routine})
        return changes


def _nested(tokens: _Tokens) -> Iterator[_Tokens]:
    yield tokens
    for token in tokens:
        if isinstance(token, _Group) and token.opening == "{":
            yield from _nested(token.items)


def _named_admin(name: str) -> str:
    label = name.lower().replace("_", "").removeprefix("batch")
    if label in _REMEDIATION:
        return "remediation"
    if label.startswith(("unfreeze", "unblacklist", "removeblacklist", "unblock")):
        return "unfreeze"
    if label.startswith(("setaddressfrozen", "setfrozen", "setblacklisted", "setblocked")):
        return "toggle"
    if label.startswith(("freeze", "addblacklist", "addblocked", "blockaddress")) or label == "blacklist":
        return "freeze"
    return ""


def _admin_order(name: str) -> int:
    label = name.lower()
    if label in {"pause", "unpause"}:
        return 2
    return int("batch" in label)


def _admin_functions(analysis: _Analysis, report: StaticScanReport) -> None:
    freeze = {}
    unfreeze = {}
    remediation = {}
    public_names = set()
    for function in analysis.public_functions():
        if any(word in function.attributes for word in ("view", "pure", "constant")):
            continue
        name = function.name
        public_names.add(name)
        label = name.lower().replace("_", "")
        if label.startswith(("initialize", "reinitialize")):
            continue
        named_action = _named_admin(name)
        if named_action == "remediation":
            remediation[name] = None
            continue
        if report.blacklist_vars and label not in {"pause", "unpause"}:
            changes = analysis.writes_policy(function)
            # Recognize administrative entry points whose storage writes are in assembly.
            if named_action in {"freeze", "unfreeze"}:
                changes = {named_action}
            elif named_action == "toggle":
                changes = {"freeze", "unfreeze"}
            if "freeze" in changes:
                freeze[name] = None
            if "unfreeze" in changes:
                unfreeze[name] = None
    if report.pause_vars:
        if "pause" in public_names:
            freeze["pause"] = None
        if "unpause" in public_names:
            unfreeze["unpause"] = None
    report.admin_freeze_fns = sorted(freeze, key=_admin_order)
    report.admin_unfreeze_fns = sorted(unfreeze, key=_admin_order)
    report.remediation_fns = sorted(
        remediation, key=lambda name: (name.lower() == "recoveryaddress", _admin_order(name)),
    )


def _add_alerts(report: StaticScanReport) -> None:
    report.static_alerts.clear()

    def alert(code: str, severity: str, title: str, detail: str) -> None:
        report.static_alerts.append({"severity": severity, "code": code, "title": title, "detail": detail})

    entries = {entry.function: entry for entry in report.entry_coverage}
    direct = entries.get("transfer")
    delegated = entries.get("transferFrom")
    approve = entries.get("approve")
    permit = entries.get("permit")
    abi_only = report.source_origin == "bytecode_abi"
    evidence = "The ABI leaves these entry-point checks unverified. " if abi_only else ""
    if report.blacklist_vars and report.paradigm not in {"whitelist_registry", "hook_guarded"}:
        transfers = [entry for entry in (direct, delegated) if entry]
        recipient_gaps = [entry.function for entry in transfers if not entry.checks_to]
        if recipient_gaps and any(
            entry.checks_msg_sender or entry.checks_from or (entry.uses_tx_origin and not abi_only)
            for entry in transfers
        ):
            alert("UNIDIRECTIONAL_NO_RECIPIENT_CHECK", "HIGH", "Recipient screening absent",
                  f"No recipient screening was identified in {', '.join(recipient_gaps)}.")
    if report.blacklist_vars and direct and direct.checks_to and not (direct.checks_msg_sender or direct.uses_tx_origin):
        alert("UNIDIRECTIONAL_NO_SENDER_CHECK", "CRITICAL", "Direct sender screening absent",
              "transfer screens the recipient and leaves the direct sender unchecked.")
    missing_owner = delegated is not None and not delegated.checks_from
    if report.blacklist_vars and missing_owner:
        alert("TRANSFER_FROM_MISSING_OWNER_CHECK", "CRITICAL", "Debited account screening absent",
              evidence + "No blacklist check of the debited account was identified in transferFrom.")
    origins = [entry.function for entry in report.entry_coverage if entry.uses_tx_origin]
    if origins:
        detail = (
            "The ORIGIN opcode appears in the bytecode. Its use in entry-point guards is unverified."
            if abi_only else f"{', '.join(origins)} screen tx.origin, which can differ from the account being screened."
        )
        alert("TX_ORIGIN_AUTH_FLAW", "CRITICAL", "Transaction-origin screening", detail)
    if report.blacklist_vars and approve and not approve.checks_msg_sender:
        detail = evidence + "No allowance-owner screening was identified in approve."
        if permit and not permit.checks_from:
            detail += " permit also lacks a verified allowance-owner check."
        alert("APPROVE_ALLOWED_WHEN_FROZEN", "HIGH" if missing_owner else "MEDIUM",
              "Frozen-account approvals", detail)
    if report.blacklist_vars and not any(
        entry.checks_identity_whitelist or entry.checks_contract_receiver for entry in report.entry_coverage
    ):
        alert("DEFI_WRAPPER_COMPOSABILITY_GAP", "MEDIUM", "Wrapper and liquidity pool screening gap",
              evidence + "No contract receiver or identity gate was identified for transfers into wrappers or AMM pools.")
    if report.paradigm == "pause_only":
        alert("PAUSE_ONLY_COLLATERAL_DAMAGE", "HIGH", "Global pause affects all users",
              "The emergency stop applies to all guarded accounts without an address-level freeze.")
    if (report.blacklist_vars or report.whitelist_vars) and not report.remediation_fns:
        detail = "No wipe, seizure, or forced-transfer function was identified for frozen balances."
        if not any(name.lower() != "unpause" for name in report.admin_unfreeze_fns):
            detail += " No address-level unfreeze function was identified."
        alert("NO_ONCHAIN_REMEDIATION", "MEDIUM", "No on-chain remediation function", detail)
    if report.paradigm == "none":
        alert("NO_SANCTIONS_CONTROLS", "LOW", "No sanctions controls identified",
              "The scan found no address screening or global pause controls.")


def _make_report(
    contracts: dict[str, _Contract], contract_name: str | None, target_id: str, name: str, source_origin: str,
    local_names: Collection[str], verified_name: str | None = None,
) -> StaticScanReport:
    report = StaticScanReport(target_id, name, _LAYER, "none", source_origin)
    if contract_name not in contracts and verified_name in contracts:
        contract_name = verified_name
    if contract_name is not None and contract_name not in contracts:
        raise ValueError(f"Contract {contract_name!r} was not found in the Solidity source")
    if contract_name is None:
        candidates = [
            _Analysis(contracts, name) for name in local_names
            if not contracts[name].abstract and contracts[name].source_priority != _TEST_SOURCE
        ]
        if not candidates:
            _add_alerts(report)
            return report
        analysis = max(candidates, key=lambda item: (len(item.entries()), len(item.order)))
    else:
        analysis = _Analysis(contracts, contract_name)
    blacklist = [symbol for symbol, kind in analysis.state.items() if kind == "blacklist"]
    report.blacklist_vars = [symbol for symbol in blacklist if "deprecated" not in symbol.lower()] or blacklist
    report.whitelist_vars = [
        symbol for symbol, kind in analysis.state.items()
        if kind in {"identity", "contract"} and "deprecated" not in symbol.lower()
    ]
    report.pause_vars = [symbol for symbol, kind in analysis.state.items() if kind == "pause"]

    exposed = {routine.name for routine in analysis.public_functions()}
    authorizations = [name for name in _AUTHORIZATION_ENTRIES if name in exposed]
    blacklist_coverage: dict[str, set[str]] = {}
    for name, routines in analysis.entries().items():
        arguments = tuple((f"@{role}",) for role in _ENTRIES[name])
        cases = [analysis.invoke(routine, arguments, frozenset()) for routine in routines]
        roles = [
            {role for kind, role in facts if kind in {"blacklist", "identity", "contract", "eoa", "origin"}}
            for facts in cases
        ]
        checked = set.intersection(*roles)
        blacklist_coverage[name] = set.intersection(*(
            {role for kind, role in facts if kind == "blacklist"} for facts in cases
        ))
        uses_origin = any("origin" in case for case in roles)
        checks_pause = all(any(kind == "pause" for kind, _ in facts) for facts in cases)
        checks_identity = all(any(kind == "identity" for kind, _ in facts) for facts in cases)
        checks_contract = all(("contract", "to") in facts or ("eoa", "to") in facts for facts in cases)
        notes = []
        guards = sorted({label for facts in cases for kind, label in facts if kind == "guard"})
        if guards:
            notes.append(f"Traced guards through {', '.join(guards)}.")
        if any(("freshness", "maxConfirmationAge") in facts for facts in cases):
            notes.append("Checks sanctions-list freshness using maxConfirmationAge.")
        if len(routines) > 1:
            notes.append(f"Analyzed {len(routines)} {name} overloads.")
        if "to" in checked and name in {"approve", "permit"}:
            notes.append("Recipient coverage refers to the allowance spender.")
        if checks_contract:
            notes.append("The entry screens contract recipients or allowance spenders.")
        if uses_origin:
            notes.append("A screening guard references tx.origin.")
        if not notes:
            if checks_pause:
                notes.append("Checks the global pause state inline.")
            if checked - {"origin"}:
                notes.append("Screens addresses with an inline guard.")
            if not notes:
                notes.append("No blocking guard was identified.")
        if name == "transferFrom" and authorizations:
            notes.append(f"EIP-3009 entry points also exposed: {', '.join(authorizations)}.")
        report.entry_coverage.append(EntryCoverage(
            function=name,
            checks_msg_sender="sender" in checked,
            checks_from="from" in checked,
            checks_to="to" in checked,
            uses_tx_origin=uses_origin,
            checks_when_not_paused=checks_pause,
            checks_identity_whitelist=checks_identity,
            checks_contract_receiver=checks_contract,
            notes=" ".join(notes),
        ))
    if any(entry.checks_identity_whitelist for entry in report.entry_coverage):
        report.paradigm = "whitelist_registry"
    elif any(entry.checks_contract_receiver for entry in report.entry_coverage):
        report.paradigm = "hook_guarded"
    elif report.blacklist_vars or any(blacklist_coverage.values()):
        direct = blacklist_coverage.get("transfer", set())
        report.paradigm = (
            "bidirectional_blacklist" if {"sender", "to"} <= direct
            else "unidirectional_blacklist"
        )
    elif any(entry.checks_when_not_paused for entry in report.entry_coverage):
        report.paradigm = "pause_only"
    _admin_functions(analysis, report)
    _add_alerts(report)
    return report


def scan_solidity_source(
    source_text: str,
    target_id: str = "custom",
    name: str = "Custom",
    contract_name: str | None = None,
    source_origin: str = "solidity_source",
) -> StaticScanReport:
    """Inspect the selected contract and the base contracts present in the source."""
    header = _VERIFIED_HEADER.search(source_text)
    contracts = _parse_contracts(list(_source_sections(source_text)))
    return _make_report(
        contracts, contract_name, target_id, name, source_origin, contracts.keys(), header[1] if header else None,
    )


def _merge_contracts(target: dict[str, _Contract], contracts: dict[str, _Contract]) -> None:
    for name, contract in contracts.items():
        if name not in target or target[name].source_priority <= contract.source_priority:
            target[name] = contract


def _read_imports(path: Path, sections: Collection[tuple[int, _Tokens]], visited: set[Path]) -> dict[str, _Contract]:
    contracts = {}
    declarations = (
        declaration for priority, tokens in sections
        if priority != _TEST_SOURCE for declaration in _declarations(tokens)
    )
    for header, _ in declarations:
        if header[:1] != ("import",):
            continue
        import_path = next((item[1:-1] for item in header if isinstance(item, str) and item[:1] in {'"', "'"}), "")
        if not import_path:
            continue
        candidates = [path.parent / import_path]
        if not import_path.startswith("."):
            candidates.extend(parent / "node_modules" / import_path for parent in path.parents)
        dependency = next((candidate.resolve() for candidate in candidates if candidate.is_file()), None)
        if dependency and dependency not in visited:
            visited.add(dependency)
            imports = list(_source_sections(dependency.read_text(encoding="utf-8-sig"), str(dependency)))
            _merge_contracts(contracts, _read_imports(dependency, imports, visited))
            _merge_contracts(contracts, _parse_contracts(imports))
    return contracts


def scan_file(
    sol_path: Path | str,
    target_id: str = "custom",
    name: str | None = None,
    contract_name: str | None = None,
) -> StaticScanReport:
    """Scan a Solidity source, ABI JSON file, or compiler artifact."""
    source_path = Path(sol_path)
    path = source_path.resolve()
    source = path.read_text(encoding="utf-8-sig")
    display_name = path.stem if name is None else name
    if source_path.suffix.lower() in {".abi", ".json"}:
        return scan_abi(source, target_id, display_name)

    header = _VERIFIED_HEADER.search(source)
    verified = header or any(part.lower() == "mainnet_verified" for part in (*source_path.parts, *path.parts))
    source_origin = "verified_mainnet" if verified else "solidity_source"
    selected = contract_name or (header[1] if header else None)
    sections = list(_source_sections(source, str(path)))
    local_contracts = _parse_contracts(sections)
    contracts = _read_imports(path, sections, {path})
    _merge_contracts(contracts, local_contracts)

    if path.name == "TrexSanctionsModule.sol" and selected in (None, "Token"):
        token = path.parent / "node_modules/@tokenysolutions/t-rex/contracts/token/Token.sol"
        if token.is_file() and "TrexSanctionsModule" in local_contracts:
            report = scan_file(token, target_id, display_name, "Token")
            module = _make_report(contracts, "TrexSanctionsModule", target_id, display_name, source_origin, ())
            report.blacklist_vars = list(dict.fromkeys(report.blacklist_vars + module.blacklist_vars))
            report.admin_freeze_fns = list(dict.fromkeys(report.admin_freeze_fns + module.admin_freeze_fns))
            if any("maxConfirmationAge" in entry.notes for entry in module.entry_coverage):
                for entry in report.entry_coverage:
                    if entry.function in {"transfer", "transferFrom"}:
                        entry.notes += " Bound TrexSanctionsModule checks list freshness using maxConfirmationAge."
            _add_alerts(report)
            return report
    return _make_report(
        contracts, contract_name, target_id, display_name, source_origin,
        [key for key, item in local_contracts.items() if item.source_priority != _TEST_SOURCE],
        header[1] if header else None,
    )


def _bytecode_hints(bytecode_hex: str | None) -> set[int]:
    if not bytecode_hex:
        return set()
    encoded = bytecode_hex.strip()
    try:
        bytecode = bytes.fromhex(encoded[2:] if encoded.lower().startswith("0x") else encoded)
    except ValueError:
        return set()  # Unlinked compiler artifacts may contain placeholders.

    metadata_length = int.from_bytes(bytecode[-2:], "big")
    metadata_start = len(bytecode) - metadata_length - 2
    if metadata_length and metadata_start >= 0:
        metadata = bytecode[metadata_start:-2]
        keys = (b"\x64ipfs", b"\x64solc", b"\x65bzzr0", b"\x65bzzr1", b"\x65vyper", b"\x6cexperimental")
        if 0xA0 <= metadata[0] <= 0xBF and (metadata == b"\xa0" or any(key in metadata for key in keys)):
            bytecode = bytecode[:metadata_start]

    hints = set()
    index = 0
    while index < len(bytecode):
        opcode = bytecode[index]
        if opcode in (0x32, 0x3B):
            hints.add(opcode)
        index += opcode - 0x5E if 0x60 <= opcode <= 0x7F else 1
    return hints


def scan_abi(
    abi: list[dict[str, Any]] | dict[str, Any] | str,
    target_id: str = "custom",
    name: str = "Custom",
    bytecode_hex: str | None = None,
) -> StaticScanReport:
    """Inventory interface controls and report opcode hints without inferring guard coverage."""
    artifact = json.loads(abi) if isinstance(abi, str) else abi
    if isinstance(artifact, dict):
        if bytecode_hex is None:
            for key in ("deployedBytecode", "bytecode"):
                value = artifact.get(key)
                value = value.get("object") if isinstance(value, dict) else value
                if isinstance(value, str) and value.strip().lower() not in {"", "0x"}:
                    bytecode_hex = value
                    break
        artifact = artifact.get("abi")
        if isinstance(artifact, str):
            artifact = json.loads(artifact)
    if not isinstance(artifact, list) or any(not isinstance(item, dict) for item in artifact):
        raise ValueError("Expected a JSON ABI array or an artifact with an abi array")

    report = StaticScanReport(target_id, name, _LAYER, "none", "bytecode_abi")
    functions = [
        item for item in artifact if item.get("type") == "function" and isinstance(item.get("name"), str)
    ]
    by_mutability: dict[bool, dict[str, None]] = {True: {}, False: {}}
    for item in functions:
        read_only = item.get("stateMutability") in ("view", "pure") or item.get("constant") is True
        by_mutability[read_only][item["name"]] = None
    getters, mutating = by_mutability[True], by_mutability[False]
    for field_name, recognized in _ABI_GETTERS.items():
        setattr(report, field_name, [getter for getter in getters if getter.lower() in recognized])

    for function in mutating:
        action = _named_admin(function)
        if action in {"freeze", "toggle"} or function == "pause" or (
            function == "confirmList" and report.blacklist_vars
        ):
            report.admin_freeze_fns.append(function)
        if action in {"unfreeze", "toggle"} or function == "unpause":
            report.admin_unfreeze_fns.append(function)
        if action == "remediation":
            report.remediation_fns.append(function)
    report.admin_freeze_fns.sort(key=_admin_order)
    report.admin_unfreeze_fns.sort(key=_admin_order)

    if any(getter.lower() != "approvedcontract" for getter in report.whitelist_vars):
        report.paradigm = "whitelist_registry"
    elif report.whitelist_vars:
        report.paradigm = "hook_guarded"
    elif report.blacklist_vars or any(fn != "pause" for fn in report.admin_freeze_fns) or any(
        fn != "unpause" for fn in report.admin_unfreeze_fns
    ):
        report.paradigm = "unidirectional_blacklist"
    elif report.pause_vars or "pause" in report.admin_freeze_fns or "unpause" in report.admin_unfreeze_fns:
        report.paradigm = "pause_only"

    names = {item["name"] for item in functions}
    hints = _bytecode_hints(bytecode_hex)
    notes = ["ABI identifies the entry point. Guard coverage is unverified."]
    if 0x32 in hints:
        notes.append("Bytecode contains ORIGIN, a contract-wide tx.origin hint.")
    if 0x3B in hints:
        notes.append("Bytecode contains EXTCODESIZE, which may indicate a contract-code check.")
    entries = [entry for entry in _CORE_ENTRIES if entry in names]
    if not entries and "moduleCheck" in names:
        entries.append("moduleCheck")
    for entry in entries:
        entry_notes = notes.copy()
        if entry == "transferFrom" and (authorizations := [fn for fn in _AUTHORIZATION_ENTRIES if fn in names]):
            entry_notes.append(f"EIP-3009 entry points also exposed: {', '.join(authorizations)}.")
        report.entry_coverage.append(EntryCoverage(entry, uses_tx_origin=0x32 in hints, notes=" ".join(entry_notes)))
    _add_alerts(report)
    return report


def scan_all_manifest_targets(manifest_path: Path | str | None = None) -> list[StaticScanReport]:
    """Scan each EVM target in manifest order, using a fallback source when needed."""
    default = Path(__file__).resolve().parent.parent / "corpus" / "manifest.json"
    path = Path(manifest_path).resolve() if manifest_path is not None else default
    manifest = json.loads(path.read_text(encoding="utf-8-sig"))
    return [_scan_manifest_target(item, path) for item in manifest["evm_targets"]]


def _scan_manifest_target(item: dict[str, Any], manifest_path: Path) -> StaticScanReport:
    tried = set()
    failure = None
    for key in ("source_file", "fallback_source_file"):
        if not (relative := item.get(key)):
            continue
        for base in (manifest_path.parent.parent, manifest_path.parent):
            path = (base / relative).resolve()
            if path in tried:
                continue
            tried.add(path)
            if path.is_file():
                try:
                    return scan_file(path, target_id=item["id"], name=item["name"], contract_name=item.get("contract_name"))
                except (OSError, ValueError) as error:
                    failure = error
    if failure is not None:
        raise failure
    raise FileNotFoundError(f"No source file found for manifest target {item['id']!r} in {manifest_path}")
