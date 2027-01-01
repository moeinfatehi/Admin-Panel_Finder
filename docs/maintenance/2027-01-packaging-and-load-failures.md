# Packaging, the build, and the reported load failures

_Written 2027-01-01. Status: diagnosis partly complete — read "What is not proven" before
telling anyone their problem is fixed._

Two users reported that these extensions will not load into Burp:

- `Backup-Finder` #3 — built from source with `gradle makeJar`, loaded into Burp 2024.5, got
  *"The provided file is not in the required format. To install extensions that have not been
  downloaded from BApp store, please use the Extensions tab"*.
- `Admin-Panel_Finder` #3 — `java.lang.Exception: Extension class is not a recognized type`.

This note records what was established, what was not, and what is left to do.

## What the published jars actually contain

Every jar this project has published packages the whole legacy Burp Extender API —
41 `burp/I*.class` files — inside the extension jar.

This was reproduced rather than assumed. Running the documented build, `gradle makeJar`, on a
fresh clone of `Backup-Finder` produced a jar with the **same entry names and the same CRCs** as
the published `Backup-Finder-v0.3.jar`; only the archive timestamps differed. The released jar is
that task's output.

The cause is in the build file:

- the API was declared as an `implementation` dependency, and
- `makeJar` copied every entry of the runtime classpath into the jar.

In `PassiveDigger` and `CVSS_Calculator` there was a second route to the same result: `src/burp`
held copies of the API interface *sources* (41 and 37 of them), kept so the NetBeans/Ant build —
whose `javac.classpath` is empty — had something to compile against. Those were compiled into
every jar, whichever build system produced it. They matched the published 1.7.22 artifact exactly.

## Why that is worth fixing regardless

Burp supplies those interfaces to extensions itself. PortSwigger's own extension template declares
the API `compileOnly`, and their manual-setup documentation shows the same. An extension jar should
contain its own classes and its real dependencies and nothing else.

## What is not proven

**That the packaged API is what broke loading for those two users.** It is the leading hypothesis
and it is not established. Two pieces of evidence point the other way:

1. The BApp Store's own build of `Backup Finder` (PortSwigger's fork, built with `./gradlew
   makeJar`) **also** packages 41 `burp/I*.class` files, and that build has been published in the
   store since 2022.
2. Static analysis of Burp 2024.5 shows the extension jar is loaded by a plain
   `java.net.URLClassLoader` whose parent is Burp's own filtering loader. The jar's loader does not
   override `loadClass` or `findClass`, so delegation is parent-first and Burp's own
   `burp.IBurpExtender` should be preferred over the copy inside the jar. If that reading is right,
   the packaged copy is inert rather than fatal.

Also unexplained: the `Backup-Finder` message is about the *file format* and ends with "please use
the Extensions tab". That reads like Burp refusing the file before it ever loads a class, which
points at which dialog was used rather than at the jar's contents.

So: the packaging was wrong and is now fixed, but nobody should be told that this was the cause of
their error until the test below has been run.

## The test that is still outstanding

Load these jars into a real Burp and record what happens, for each of:

| Jar | Expectation |
| --- | --- |
| built by the old `gradle makeJar` (API packaged) | does it load? |
| built by the new `./gradlew makeJar` (API not packaged) | does it load? |
| the published release jar | does it load? |

on Burp 2024.5 (the version in the report) and on a current release.

Notes for whoever runs it:

- Burp needs a display. `Xvfb` plus a private `HOME` works; give Burp its own project file and its
  own `--user-config-file`, and declare the extension in that config with `"output": "console"` and
  `"errors": "console"` so the result appears on stdout rather than only in the UI.
- With no window manager, dialogs never take keyboard focus. Drive the start-up dialogs by clicking
  their button positions (`java.awt.Robot` works on Xvfb), not by sending keystrokes.
- Burp Suite Professional will not start from a copied preferences tree without re-entering a
  licence key. Do not do that. Burp Suite Community has the same build number and the same
  extension loader, and needs no licence — use it.
- An extension that loaded is visible both as its own tab in the Burp window and, for the two
  finders, as the `Project Git URL:` line they print from `registerExtenderCallbacks`.

## The build failure of 2027-01-01, and what it teaches

The first run of the corrected build reported `BUILD FAILED` for all four projects while still
producing a correct-looking jar, and the harness around it copied those jars onward as good. The
jars turned out to be genuine — each contains the version constant set earlier in the same run and
Java 17 bytecode, which no earlier artifact had — but that was luck, not design.

The cause was a `doLast` block added to `makeJar` to check the finished archive. It ran after the
jar had been written, so the jar was complete and the task still failed. That block has been
removed; the same check now lives in `scripts/check-ci.sh`, which is plain shell and can be
exercised without Gradle.

Two rules came out of it, both now enforced by `scripts/check-ci.sh`:

- a step's failure must be reported as a failure, and
- a build that produced no jar must never be allowed to fall back on a jar left over from a
  previous build.

## What a correct build and a correct jar look like

```
./gradlew makeJar          # or gradlew.bat makeJar on Windows
./scripts/check-ci.sh      # the gate: builds, then checks the jar
```

A correct jar:

- contains `burp/BurpExtender.class`;
- contains **no** `burp/I*.class` — Burp supplies those;
- contains this extension's own packages and its resources under `files/`
  (`CVSS_Calculator` has no `files/` resources);
- is Java 17 bytecode (class major version 61) or lower.

`scripts/check-ci.sh` checks all of that and fails if the build produced no jar.

## Still to do

- Run the load test above and record the result.
- Only then answer `Backup-Finder` #3 and `Admin-Panel_Finder` #3, and only then say what the cause
  was.
- Cut releases once the cause is confirmed, and update the two BApp Store listings
  (`Backup Finder` shows 0.2, `CVSS Calculator` shows 1.0). A store update is a pull request
  against PortSwigger's fork of this repository plus an "Update for existing extension" issue on
  `PortSwigger/extension-portal`. Submission needs the Founder's decision; nothing has been sent.

## Verification status as of 2027-01-01

The build and the gate are verified; the load behaviour is not.

Verified, on a clean checkout of this branch built by GitHub Actions from the committed source
(not on a developer machine):

- `./gradlew makeJar` succeeds — the wrapper, the `compileOnly` API dependency and the Java 17
  target all work from a bare clone with only a JDK present;
- `scripts/check-ci.sh` reports `gate: all passed`;
- the resulting jar is a readable archive containing `burp/BurpExtender.class`, zero
  `burp/I*.class`, and Java 17 bytecode.

Not verified: whether any of this changes what Burp does with the jar. No jar from this branch has
been loaded into Burp. That is the outstanding test described above, and until it is done the two
open issues should not be told that their problem is solved.
