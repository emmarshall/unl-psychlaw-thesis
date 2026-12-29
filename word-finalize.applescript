-- word-finalize.applescript: run by finalize-word.sh; Word updates the fields, saves the release .docx and exports its PDF.

on runStep(label, src)
	try
		set r to run script src
		try
			log label & ": " & (r as text)
		on error
			log label & ": ok"
		end try
		return true
	on error errMsg number errNum
		log label & ": FAILED (" & errNum & ") " & errMsg
		return false
	end try
end runStep

on run argv
	set workPath to item 1 of argv
	set finalPath to item 2 of argv
	set pdfPath to item 3 of argv
	set workHFS to (POSIX file workPath) as text
	set finalHFS to (POSIX file finalPath) as text
	set pdfHFS to (POSIX file pdfPath) as text
	set tellW to "tell application \"/Applications/Microsoft Word.app\"" & linefeed
	set tocSrc to tellW & "set t to content of text object of table of contents 1 of active document" & linefeed & "end tell" & linefeed & "if (length of t) > 900 then set t to text 1 thru 900 of t" & linefeed & "return t"
	with timeout of 1500 seconds
		tell application "/Applications/Microsoft Word.app"
			activate
			open file name workPath add to recent files false
			delay 5
			set d to active document
			set ownedPath to full name of d
			if ownedPath is not workPath and ownedPath is not workHFS then error "Unexpected document; nothing was changed."
			log "Opened the work copy; Word " & version
		end tell
		my runStep("1 set Print Layout", tellW & "set view type of view of active window to page view" & linefeed & "end tell")
		tell application "/Applications/Microsoft Word.app" to repaginate active document
		delay 15
		my runStep("2a lists: count", tellW & "count of tables of figures of active document" & linefeed & "end tell")
		my runStep("2b update page numbers, list 1", tellW & "update page numbers (table of figures 1 of active document)" & linefeed & "end tell")
		my runStep("2c update page numbers, list 2", tellW & "update page numbers (table of figures 2 of active document)" & linefeed & "end tell")
		my runStep("3 update page numbers, contents", tellW & "update page numbers (table of contents 1 of active document)" & linefeed & "end tell")
		tell application "/Applications/Microsoft Word.app" to repaginate active document
		delay 10
		my runStep("4 update page numbers, contents (again)", tellW & "update page numbers (table of contents 1 of active document)" & linefeed & "end tell")
		my runStep("5 contents now", tocSrc)
		my runStep("6 save the release file", "with timeout of 1200 seconds" & linefeed & tellW & "save as active document file name \"" & finalHFS & "\" file format format document add to recent files false" & linefeed & "end tell" & linefeed & "end timeout")
		set saved to false
		repeat 120 times
			try
				do shell script "test -f " & quoted form of finalPath
				set saved to true
				exit repeat
			end try
			delay 5
		end repeat
		if not saved then error "The release Word file was not saved; stopping."
		log "6 release file present"
		delay 10
		set exported to false
		repeat 12 times
			if my runStep("7 export Word's PDF", "with timeout of 600 seconds" & linefeed & tellW & "save as active document file name \"" & pdfHFS & "\" file format format PDF add to recent files false" & linefeed & "end tell" & linefeed & "end timeout") then
				set exported to true
				exit repeat
			end if
			delay 10
		end repeat
		if exported then
			log "7 Word's PDF of the release file exported."
		else
			log "7 Word's PDF NOT exported; open the release file in Word and use File > Save As > PDF."
		end if
		tell application "/Applications/Microsoft Word.app"
			try
				close active document saving no
				log "8 Closed."
			on error errMsg
				log "8 Close not confirmed (" & errMsg & "); the release file may still be open."
			end try
		end tell
		return "Release Word file made."
	end timeout
end run
