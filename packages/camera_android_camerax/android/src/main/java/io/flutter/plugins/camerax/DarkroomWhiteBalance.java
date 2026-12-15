// DARKROOM PATCH: the white balance the phone chose, for the film's light.

package io.flutter.plugins.camerax;

import android.hardware.camera2.CameraCaptureSession;
import android.hardware.camera2.CaptureRequest;
import android.hardware.camera2.CaptureResult;
import android.hardware.camera2.TotalCaptureResult;
import android.hardware.camera2.params.RggbChannelVector;
import android.os.SystemClock;
import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

/**
 * The auto white balance's colour gains on the latest viewfinder frame
 * (CaptureResult.COLOR_CORRECTION_GAINS: red, green, blue), the camera they
 * came from and when (elapsedRealtime ms). MainActivity's "whiteBalance"
 * reads them at the shutter; the app works out the light from them and the
 * sensor's colour matrices (Film Engine 2).
 */
public final class DarkroomWhiteBalance {
  private DarkroomWhiteBalance() {}

  public static volatile @Nullable float[] gains;
  public static volatile @Nullable String cameraId;
  public static volatile long at;

  public static final CameraCaptureSession.CaptureCallback callback =
      new CameraCaptureSession.CaptureCallback() {
        @Override
        public void onCaptureCompleted(
            @NonNull CameraCaptureSession session,
            @NonNull CaptureRequest request,
            @NonNull TotalCaptureResult result) {
          final RggbChannelVector g = result.get(CaptureResult.COLOR_CORRECTION_GAINS);
          if (g == null) return;
          gains =
              new float[] {
                g.getRed(), (g.getGreenEven() + g.getGreenOdd()) / 2f, g.getBlue(),
              };
          try {
            cameraId = session.getDevice().getId();
          } catch (RuntimeException e) {
            cameraId = null;
          }
          at = SystemClock.elapsedRealtime();
        }
      };
}
