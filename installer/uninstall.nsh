; Runs while Unhurried is being removed. An update also removes the old version first, and must leave everything here alone.
!macro customUnInstall
  ${ifNot} ${isUpdated}
    ; "Start with Windows" in the app's settings
    DeleteRegValue HKCU "Software\Microsoft\Windows\CurrentVersion\Run" "${PRODUCT_NAME}"
    DeleteRegValue HKCU "Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run" "${PRODUCT_NAME}"

    ; With /S nobody is there to answer, so the dictations stay.
    ${GetParameters} $R0
    ClearErrors
    ${GetOptions} $R0 "/S" $R1
    ${if} ${Errors}
      MessageBox MB_YESNO|MB_ICONQUESTION|MB_DEFBUTTON2 "Delete your dictations and settings from this PC too?$\r$\n$\r$\nChoose No to keep them for next time." IDNO keepDictations
      RMDir /r "$APPDATA\${PRODUCT_FILENAME}"
      keepDictations:
    ${endIf}
  ${endIf}
!macroend
