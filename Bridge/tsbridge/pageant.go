package main

// Pageant (PuTTY's SSH agent) for the SSH jump host route and SSH tabs (issue #54).
//
// Pageant 0.75 and later also serves the OpenSSH agent protocol on a named pipe
// \\.\pipe\pageant.<user>.<sha256 hex>. The hex part is derived with CryptProtectMemory, so rather than recomputing
// it, the pipes are listed and a candidate is only used when the process serving it runs as the same Windows user as
// this process: a pipe with that name created by another user (pipe names are global on a terminal server) is
// never used. The older WM_COPYDATA protocol of Pageant is not supported.

import (
	"errors"
	"fmt"
	"io"
	"os"
	"regexp"
	"strings"

	"golang.org/x/sys/windows"
)

var pageantPipePattern = regexp.MustCompile(`^pageant\.[^\\/]+\.[0-9a-f]{64}$`)

// pageantList is a test hook: the pipe names under \\.\pipe\.
var pageantList = listPipes

func listPipes() ([]string, error) {
	var data windows.Win32finddata
	pattern, _ := windows.UTF16PtrFromString(`\\.\pipe\*`)
	h, err := windows.FindFirstFile(pattern, &data)
	if err != nil {
		return nil, err
	}
	defer windows.FindClose(h)
	var names []string
	for {
		names = append(names, windows.UTF16ToString(data.FileName[:]))
		if err := windows.FindNextFile(h, &data); err != nil {
			break
		}
	}
	return names, nil
}

// pipeServerIsOwnUser: the process at the other end of the pipe runs as the same user as this process.
func pipeServerIsOwnUser(f *os.File) (bool, error) {
	var pid uint32
	if err := windows.GetNamedPipeServerProcessId(windows.Handle(f.Fd()), &pid); err != nil {
		return false, err
	}
	p, err := windows.OpenProcess(windows.PROCESS_QUERY_LIMITED_INFORMATION, false, pid)
	if err != nil {
		return false, err
	}
	defer windows.CloseHandle(p)
	var token windows.Token
	if err := windows.OpenProcessToken(p, windows.TOKEN_QUERY, &token); err != nil {
		return false, err
	}
	defer token.Close()
	theirs, err := token.GetTokenUser()
	if err != nil {
		return false, err
	}
	ours, err := windows.GetCurrentProcessToken().GetTokenUser()
	if err != nil {
		return false, err
	}
	return windows.EqualSid(theirs.User.Sid, ours.User.Sid), nil
}

// findPageant opens Pageant's OpenSSH pipe of this user and returns the connection and the pipe path.
func findPageant() (io.ReadWriteCloser, string, error) {
	names, err := pageantList()
	if err != nil {
		return nil, "", fmt.Errorf("de named pipes konden niet worden gelezen: %v", err)
	}
	foreign := false
	for _, name := range names {
		if !pageantPipePattern.MatchString(name) {
			continue
		}
		path := `\\.\pipe\` + name
		f, err := os.OpenFile(path, os.O_RDWR, 0)
		if err != nil {
			continue
		}
		own, err := pipeServerIsOwnUser(f)
		if err == nil && own {
			return f, path, nil
		}
		f.Close()
		foreign = true
	}
	if foreign {
		return nil, "", errors.New("Pageant draait wel, maar niet onder jouw Windows-account")
	}
	return nil, "", errors.New("Pageant is niet gevonden: start Pageant (PuTTY 0.75 of nieuwer) en laad de sleutel erin")
}

// pageantDial is a test hook.
var pageantDial = func() (io.ReadWriteCloser, error) {
	c, _, err := findPageant()
	return c, err
}

// pageantPipeForSsh: the pipe path in the form Windows OpenSSH accepts for IdentityAgent (forward slashes, as
// "pageant --openssh-config" writes it).
func pageantPipeForSsh() (string, error) {
	c, path, err := findPageant()
	if err != nil {
		return "", err
	}
	c.Close()
	if strings.ContainsAny(path, " \"'%") {
		return "", errors.New("de naam van de Pageant-pipe bevat een spatie, aanhalingsteken of %; geef ssh.exe die niet mee")
	}
	return strings.ReplaceAll(path, `\`, `/`), nil
}
