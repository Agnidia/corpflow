---
name: test-coverage
description: Analyze test coverage gaps and generate recommendations for improving test quality
argument-hint: '[--path <dir>] [--threshold <n>] [--report] [--critical-only] [--platform <p>]'
allowed-tools: Read, Glob, Grep, Write, Skill, Bash(swift test:*), Bash(xcodebuild:*), Bash(gradle:*), Bash(./gradlew:*), Bash(npm:*), Bash(npx:*), Bash(pnpm:*), Bash(yarn:*), Bash(jest:*), Bash(vitest:*), Bash(pytest:*), Bash(uv:*), Bash(go test:*), Bash(cargo:*), Bash(ctest:*), Bash(bats:*)
related:
  - agents/qa-engineer.md
  - commands/test-plan.md
---

# Test Coverage Command

Analyze test coverage gaps and generate recommendations for improving test quality.

## Options

| Option | Values | Effect |
|--------|--------|--------|
| `--path <dir>` | any directory | Analyze that subtree only (default: entire project) |
| `--threshold <n>` | percentage | Coverage target (default: 80) |
| `--report` | — | Write a detailed markdown summary to `.context/audits/test-coverage-<YYYYMMDD-HHMMSS>.md`, linking the toolchain's own coverage artifact; the only file this command creates |
| `--critical-only` | — | Focus on critical/high-risk areas |
| `--platform <p>` | `apple`, `android`, `web`, `systems`, `backend`, `ai`, `all` | Target platform context (default: `all`; detected per `skills/shared/platform-detection.md`) |

## Examples

<examples>

```
/test-coverage [--path <dir>] [--threshold <n>] [--report] [--critical-only] [--platform <p>]
/test-coverage
/test-coverage --path src/auth --threshold 90 --report
/test-coverage --critical-only --platform apple
```

</examples>

## Output Format

<output_format>

```markdown
# Test Coverage Analysis

## Summary
| Metric | Current | Target | Status |
|--------|---------|--------|--------|
| Line Coverage | 72% | 80% | ⚠️ Below |
| Branch Coverage | 65% | 75% | ⚠️ Below |
| Function Coverage | 85% | 80% | ✅ Met |

## Coverage by Module

| Module | Lines | Branches | Functions | Risk |
|--------|-------|----------|-----------|------|
| src/auth | 45% | 38% | 60% | 🔴 High |
| src/api | 78% | 72% | 88% | 🟡 Medium |
| src/utils | 92% | 88% | 95% | 🟢 Low |
```

### Template — gaps and recommended actions

One entry per gap, grouped under 🔴 High / 🟡 Medium priority headings. Each names the untested
functions or branches with line ranges, the risk it carries, and one recommendation. Ranked
actions close the section.

```markdown
<!-- …continued: critical gaps, recommended actions -->
## Critical Gaps

### 🔴 High Priority

#### src/auth/oauth.ts (45% coverage)
**Untested Functions:**
- `handleCallback()` - Lines 45-78
- `refreshToken()` - Lines 112-145

**Risk**: Security-critical authentication logic without tests

**Recommendation**: Add integration tests for OAuth flow

## Recommended Actions

| Priority | Action | Effort | Impact |
|----------|--------|--------|--------|
| 1 | Add OAuth flow integration tests | M | High |
| 2 | Test session error handling | S | Medium |
| 3 | Add API error response tests | S | Medium |
```

### Template — untested files and quality metrics

```markdown
<!-- …continued: files without tests, test quality metrics -->
## Files Without Tests

| File | Lines | Risk Assessment |
|------|-------|-----------------|
| src/auth/oauth.ts | 180 | 🔴 Critical - needs tests |
| src/utils/crypto.ts | 45 | 🔴 Critical - security |
| src/ui/Toast.tsx | 32 | 🟢 Low - simple UI |

## Test Quality Metrics

| Metric | Value | Status |
|--------|-------|--------|
| Assertion Density | 2.3/test | ✅ Good |
| Test Isolation | 95% | ✅ Good |
| Flaky Tests | 3 | ⚠️ Needs attention |
| Avg Test Duration | 45ms | ✅ Good |
```

### Template — selection marker coverage

Share of test files carrying `skills/shared/test-selection-syntax.md` markers. With low coverage,
selection falls back to filename correlation and the run degrades to `scoped`.

```markdown
<!-- …continued: selection marker coverage -->
## Selection Marker Coverage

| Marker | Tests Annotated | % of Total | Status |
|--------|-----------------|------------|--------|
| `@test-required` | 5 | 10% | — |
| `@depends-on:` | 18 | 36% | ⚠️ Below 50% target |
| `@test-tag:` | 12 | 24% | — |
| **Any marker** | **22** | **44%** | ⚠️ Below 50% target — `test_mode: build-only` will warn |
```

#### Untagged tests

```markdown
<!-- …continued: untagged tests -->
### Untagged Tests

| File | Tests | Recommendation |
|------|-------|----------------|
| tests/test_user_repository.py | 8 | Add `@depends-on: UserRepository` |
| Tests/AppLaunchTests.swift | 1 | Add `@test-required` (smoke test) |
```

#### Framework compliance

"Expected" is the project's established framework for that layer, from
`skills/shared/testing-strategy.md § Framework by platform` plus what the repo already uses; flag
divergence from that, not from a particular vendor. Typical divergences: a second framework beside
the existing one, a legacy runner on new modules, integration tests hitting a shared live
environment, evals with no recorded threshold.

```markdown
<!-- …continued: framework compliance -->
## Testing Framework Compliance

| Layer | Expected (this repo) | Found | Status |
|-------|----------------------|-------|--------|
| Unit | <e.g. Vitest / Swift Testing / JUnit 5 / pytest> | <actual> | ✅ / ⚠️ mixed frameworks |
| Integration | <e.g. Testcontainers / Robolectric / MSW> | <actual> | ✅ |
| UI / E2E | <e.g. Playwright / XCUITest / Compose UI test> | <actual> | ✅ |
```

</output_format>

## Running the suite

Coverage numbers need a run. Invoke the detected platform's `/<plugin>:build-test` with `Skill`; it
knows the repo's build system, coverage flags, and report location. Fall back to the scoped runners in
`allowed-tools` only when no plugin covers the repo, and pick the runner from the repo, not by
assuming Swift.
