when defined(threads):
  switch("mm", "atomicArc")
else:
  switch("mm", "arc")