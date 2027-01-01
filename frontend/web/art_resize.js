// One dedicated worker for the skin's static WebPs. Match Flutter web's
// ImageDecoder, including its copy of a full-size VideoFrame. In Chromium
// even that copy can block the caller until the bitmap is ready.
'use strict';
self.onmessage = async ({data: {id, bytes, width}}) => {
  let decoder, frame, bitmap;
  try {
    decoder = new ImageDecoder({
      type: 'image/webp',
      data: bytes,
      premultiplyAlpha: 'premultiply',
      colorSpaceConversion: 'default',
    });
    await Promise.all([decoder.tracks.ready, decoder.completed]);
    frame = (await decoder.decode({frameIndex: 0, completeFramesOnly: false})).image;
    bitmap = width >= frame.displayWidth
      ? await createImageBitmap(frame)
      : await createImageBitmap(frame, {
          resizeWidth: width,
          resizeHeight: Math.round(frame.displayHeight * width / frame.displayWidth),
          resizeQuality: 'high',
        });
    self.postMessage({id, bitmap}, [bitmap]);
  } catch (_) {
    bitmap?.close();
    self.postMessage({id, bitmap: null});
  } finally {
    frame?.close();
    decoder?.close();
  }
};

// Until the script and its APIs are ready the app uses Flutter's decoder.
if (typeof ImageDecoder === 'function' && typeof createImageBitmap === 'function') {
  self.postMessage({id: 0});
} else {
  self.close();
}
