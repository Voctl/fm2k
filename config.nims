# FileMan needs threads for dir/file operations off the UI thread
# (std/threadpool). Passed on every compile in this project.
switch("threads", "on")
