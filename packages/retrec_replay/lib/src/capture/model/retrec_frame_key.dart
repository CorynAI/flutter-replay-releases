/// Every header value of a frame except its timing, plus the scheduler run and revision it was captured in.
typedef RetrecFrameKey = ({
  int imageWidth,
  int imageHeight,
  int rootLeft,
  int rootTop,
  int rootWidth,
  int rootHeight,
  int viewWidth,
  int viewHeight,
  int geometryRevision,
  int run,
  bool isOvermasked,
  int runId,
  int captureRevision,
});
