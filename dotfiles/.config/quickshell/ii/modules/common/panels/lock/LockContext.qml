import qs
import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pam

Scope {
    id: root

    enum ActionEnum { Unlock, Poweroff, Reboot }

    signal shouldReFocus()
    signal unlocked(targetAction: var)
    signal failed()
    signal userActivity()

    // These properties are in the context and not individual lock surfaces
    // so all surfaces can share the same state.
    property string currentText: ""
    property bool unlockInProgress: false
    property bool showFailure: false
    property bool fingerprintsConfigured: false
    property var targetAction: LockContext.ActionEnum.Unlock
    property bool alsoInhibitIdle: false
    property int remainingSleepMinutes: 15
    property double lastActivityNoteMs: 0
    property int failedAttempts: 0
    property int attemptLimit: 25
    property bool lockoutActive: false
    property int lockoutDurationMs: 60000
    property int lockoutRemainingMs: 0
    property double lockoutDeadline: 0

    function noteActivity() {
        const now = Date.now();
        if (now - root.lastActivityNoteMs >= 1000) {
            root.lastActivityNoteMs = now;
            root.userActivity();
        }
    }

    function resetTargetAction() {
        root.targetAction = LockContext.ActionEnum.Unlock;
    }

    function clearText() {
        root.currentText = "";
    }

    function resetClearTimer() {
        passwordClearTimer.restart();
    }

    function reset() {
        root.resetTargetAction();
        root.clearText();
        root.unlockInProgress = false;
        stopFingerPam();
    }

    Timer {
        id: passwordClearTimer
        interval: 10000
        onTriggered: {
            root.reset();
        }
    }

    onCurrentTextChanged: {
        root.noteActivity();
        if (currentText.length > 0) {
            showFailure = false;
            GlobalStates.screenUnlockFailed = false;
        }
        GlobalStates.screenLockContainsCharacters = currentText.length > 0;
        passwordClearTimer.restart();
    }

    function tryUnlock(alsoInhibitIdle = false) {
        root.alsoInhibitIdle = alsoInhibitIdle;
        if (root.lockoutActive) {
            root.showFailure = true;
            return;
        }
        root.unlockInProgress = true;
        pam.start();
    }

    function tryFingerUnlock() {
        if (root.fingerprintsConfigured) {
            fingerPam.start();
        }
    }

    function stopFingerPam() {
        if (fingerPam.active) {
            fingerPam.abort();
        }
    }

    Process {
        id: fingerprintCheckProc
        running: true
        command: ["bash", "-c", "fprintd-list $(whoami)"]
        stdout: StdioCollector {
            id: fingerprintOutputCollector
            onStreamFinished: {
                root.fingerprintsConfigured = fingerprintOutputCollector.text.includes("Fingerprints for user");
            }
        }
        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0) {
                // console.warn("[LockContext] fprintd-list command exited with error:", exitCode, exitStatus);
                root.fingerprintsConfigured = false;
            }
        }
    }
    
        PamContext {
            id: pam

            // pam_unix will ask for a response for the password prompt
            onPamMessage: {
                if (this.responseRequired) {
                    this.respond(root.currentText);
                }
            }

            // pam_unix won't send any important messages so all we need is the completion status.
            onCompleted: result => {
                if (result == PamResult.Success) {
                    root.unlocked(root.targetAction);
                    stopFingerPam();
                    root.failedAttempts = 0;
                    root.lockoutActive = false;
                    root.lockoutRemainingMs = 0;
                    root.lockoutDeadline = 0;
                    lockoutTimer.stop();
                } else {
                    root.clearText();
                    root.unlockInProgress = false;
                    GlobalStates.screenUnlockFailed = true;
                    root.showFailure = true;
                    root.failedAttempts += 1;
                    if (root.failedAttempts >= root.attemptLimit && !root.lockoutActive) {
                        root.lockoutActive = true;
                        root.lockoutDeadline = Date.now() + root.lockoutDurationMs;
                        root.lockoutRemainingMs = root.lockoutDurationMs;
                        lockoutTimer.restart();
                    }
                }
            }
        }

    PamContext {
        id: fingerPam

        configDirectory: "pam"
        config: "fprintd.conf"

        onCompleted: result => {
            if (result == PamResult.Success) {
                root.unlocked(root.targetAction);
                stopFingerPam();
            } else if (result == PamResult.Error) { // if timeout or etc..
                tryFingerUnlock()
            }
        }
    }

    Timer {
        id: lockoutTimer
        interval: 250
        repeat: true
        running: false
        triggeredOnStart: false
        onTriggered: {
            const remaining = root.lockoutDeadline - Date.now();
            if (remaining <= 0) {
                root.failedAttempts = 0;
                root.lockoutActive = false;
                root.lockoutRemainingMs = 0;
                root.lockoutDeadline = 0;
                lockoutTimer.stop();
                return;
            }
            root.lockoutRemainingMs = remaining;
        }
    }
}
