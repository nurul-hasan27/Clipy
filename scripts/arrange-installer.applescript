-- Lays out the window people see when they open Clipy.dmg.
-- Positions match Resources/Installer/background.html (740 x 484 pt).
tell application "Finder"
	tell disk "Clipy"
		open
		tell container window
			set current view to icon view
			set toolbar visible to false
			set statusbar visible to false
			set pathbar visible to false
			set the bounds to {200, 120, 940, 636}
		end tell
		set options to the icon view options of container window
		set arrangement of options to not arranged
		set icon size of options to 128
		set text size of options to 14
		set background picture of options to file ".background:background.tiff"
		set position of item "Clipy.app" to {179, 130}
		set position of item "Applications" to {561, 130}
		-- Macs that show hidden files would list these over the picture.
		repeat with hiddenName in {".background", ".fseventsd", ".DS_Store", ".Trashes"}
			try
				set position of item (hiddenName as text) to {370, 1000}
			end try
		end repeat
		close
		open
		delay 1
		close
	end tell
end tell
