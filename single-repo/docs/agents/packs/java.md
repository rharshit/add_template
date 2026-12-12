# Java pack

Review checklist for Java services (Spring Boot or Quarkus): security, errors, layering, data, tests.

## When a project names this pack

A project names this pack in its `CODE_STYLE.md` when it ships Java code. The generic code
reviewer reads it to know what to look for in a `.java` diff, the test reviewer reads its testing
items, and the gate fixer reads the diagnostic commands to reproduce a failing step. Detect the
framework first from the build file (`pom.xml`, `build.gradle`, `build.gradle.kts`): apply the
framework-specific items only to the framework actually present, and say so when both or neither
is found. The pack reports findings; it never rewrites code.

## Diagnostic commands

```bash
git diff -- '*.java'
./mvnw verify -q            # or: ./gradlew check
./mvnw checkstyle:check
./mvnw spotbugs:check
./mvnw dependency-check:check
grep -rn "FetchType.EAGER" src/main/java --include="*.java"
grep -rn "@Autowired" src/main/java --include="*.java"
```

The project's real commands live in `CODE_STYLE.md` and `tools/gate.conf`; use those first and
treat the list above as read-only extras.

## Checklist

### CRITICAL

- SQL built by string concatenation (`@Query`, `JdbcTemplate`, native queries): bind parameters.
- User input reaching `ProcessBuilder`, `Runtime.exec`, `ScriptEngine.eval` or `new File(input)`.
- Secret, token or password literal in source, or logged near auth code (rule 14).
- Request body accepted without Bean Validation (`@RequestBody` or form body without `@Valid`).
- Swallowed exception: empty `catch`, or `catch (Exception e) {}` with no log and no rethrow
  (rule 12).
- `Optional.get()` without a presence check; use `orElseThrow` with a meaningful exception.
- Wrong status for the outcome: 200 with a null body for a missing item, no 201 on creation.
- Timestamp built from `LocalDateTime` or the system zone instead of an injected `Clock` (rule 23).

### HIGH

- Field injection (`@Autowired` on a field, bare CDI field): constructor injection only.
- Business logic in a controller or resource; it must delegate to the service layer at once.
- `@Transactional` on a controller or repository, or missing on a mutating service method, or
  without `readOnly` on a read-only one (rule 19).
- JPA entity returned straight from an endpoint: map to a DTO or record.
- N+1: `FetchType.EAGER` on a collection, or a lazy association touched in a loop; use a fetch
  join or an entity graph.
- Unbounded list endpoint: a `List<T>` result with no page or limit.
- A mutating `@Query` without `@Modifying` and a transaction.
- `CascadeType.ALL` with `orphanRemoval` that nobody confirmed as intended.
- Blocking call (JDBC, file I/O, `Thread.sleep`) on a reactive or non-blocking thread (Quarkus).
- Centralised exception handling missing (`@RestControllerAdvice`, `ExceptionMapper`); each
  endpoint maps errors its own way (rule 12).

### MEDIUM

- Mutable instance field in a singleton-scoped bean: a race.
- `CompletableFuture` or `@Async` on the default executor: unbounded threads (rule 11).
- Long-running scheduled method that blocks the scheduler thread, with no skip-on-overlap.
- String concatenation in a loop, raw generic types, `instanceof` plus cast instead of a pattern.
- Service method returning null where `Optional` or an exception states the contract.
- Whole-application test annotation used for a unit test; plain JUnit with mocks is enough.
- `Thread.sleep` in a test: use an awaiting assertion. Weak test names such as `testFindUser`.
- Retry without jitter, idempotency key checked after the state change, no guard on an illegal
  state transition, compensation that can partly succeed, no dead-letter path.

## Common false positives

- `@Autowired` on a field inside a test class is accepted by the framework; not a production defect.
- `FetchType.EAGER` on a single-valued, always-needed association is often intended.
- A deliberately disabled CSRF filter on a stateless token API is fine when the reason is written down.
- `catch` that logs with context and rethrows a typed exception is not swallowing.
