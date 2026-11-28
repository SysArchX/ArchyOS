import os
import subprocess

from PySide6.QtCore import QThread, Signal


class CommandRunner(QThread):
    """Runs a shell command off the UI thread and streams its result once.

    INTENCIONAL: este é o Terminal do usuário, não uma chamada interna.
    Outros módulos devem sempre usar subprocess com argv.
    """

    resultReady = Signal(str)

    def __init__(self, command, cwd=None, timeout=25, parent=None):
        super().__init__(parent)
        self.command = command
        self.cwd = cwd
        self.timeout = timeout
        self._proc = None

    def run(self):
        kwargs = {}
        if os.name == "nt":
            kwargs["creationflags"] = 0x08000000  # CREATE_NO_WINDOW
        else:
            kwargs["executable"] = "/bin/bash"
        try:
            self._proc = subprocess.Popen(
                self.command,
                shell=True,
                cwd=self.cwd or None,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                text=True,
                encoding="utf-8",
                errors="replace",
                **kwargs,
            )
            try:
                output, _ = self._proc.communicate(timeout=self.timeout)
            except subprocess.TimeoutExpired:
                self._proc.kill()
                output, _ = self._proc.communicate()
                output = (output or "") + "\n[timeout] processo encerrado"
            self.resultReady.emit(output or "")
        except Exception as exc:
            self.resultReady.emit(f"erro: {exc}")

    def kill(self):
        try:
            if self._proc and self._proc.poll() is None:
                self._proc.kill()
                return True
        except Exception:
            pass
        return False
