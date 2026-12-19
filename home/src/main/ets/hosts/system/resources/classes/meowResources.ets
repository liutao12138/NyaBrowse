import lazy { image } from "@kit.ImageKit";
import lazy { meow, meowLevel } from "../../../../catstypicalframework/utils/catsLogger";
import lazy { fileCopy, fileDocumentPick2Path, galleryPick2Path } from "../../../../catstypicalframework/utils/storage";
import lazy { defaultAnimation, getMySettings } from "../../../../components/settings";
import { readBackgroundImageConcurrent } from "../scripts/storage";

/**
 * A background the app ships with. No I/O, no decoding from disk — just a
 * resource handle, so switching between them costs nothing.
 */
export class meowBackgroundPreset {
  /** The label shown in the picker. */
  readonly label: Resource;
  /** The bundled image. */
  readonly source: Resource;
  /**
   * Whether the image is dark enough that light text is needed on top of it.
   * The new-tab greeting has no card behind it, so unlike the search bar it
   * cannot rely on a plate for contrast — it has to know the backdrop's tone.
   */
  readonly isDark: boolean;

  constructor(label: Resource, source: Resource, isDark: boolean = false) {
    this.label = label;
    this.source = source;
    this.isDark = isDark;
  }
}

/**
 * What the backdrop should be. Either one of the bundled presets (by index,
 * -1 for none) or the user's own file, which always wins over a preset.
 */
export enum meowBackgroundMode {
  NONE = -1,
  PRESET = 0,
  CUSTOM = 1,
}

/**
 * The one who manages miscallaneous resources.
 */
@ObservedV2
export class meowResources {
  // Settings
  backgroundImagePath: string;

  /** Which bundled preset is active. Ignored while a custom file is in use. */
  @Trace presetIndex: number = 0;

  /**
   * A custom file picked by the user. Once set it takes precedence over every
   * preset, which is what "my own wallpaper" should mean.
   */
  @Trace customImage: image.PixelMap | undefined = undefined;

  // The bundled set. Low-saturation gradients on purpose: the backdrop sits
  // behind a search box, shortcuts and page content, so anything with a strong
  // subject or a saturated hue fights the text on top of it.
  readonly presets: meowBackgroundPreset[] = [
    new meowBackgroundPreset($r('app.string.Background_soft'), $r('app.media.bg_soft'), false),
    new meowBackgroundPreset($r('app.string.Background_aurora'), $r('app.media.bg_aurora'), false),
    new meowBackgroundPreset($r('app.string.Background_night'), $r('app.media.bg_night'), true),
  ];

  constructor(backgroundImagePath: string) {
    this.backgroundImagePath = backgroundImagePath;
    // Deliberately NOT reading settings here: `meowManagedSettings` loads its
    // file asynchronously and is not `ready` yet at this point, so entry #91
    // would still hold the built-in default. `loadBackgroundImage()` runs
    // after init and does it instead.
  }

  /**
   * Reads the active preset back from settings. Without this the choice was
   * lost on every restart, which made the picker feel broken.
   *
   * Settings entry #91 (`background_preset`). `meowManagedSettings` is created
   * before this class in `flows.ets`, so it is safe to read here.
   */
  private restorePresetFromSettings() {
    const attempt = (triesLeft: number): void => {
      const settings = getMySettings();
      if (!settings.ready) {
        // The settings file is still being read. Come back shortly.
        if (triesLeft <= 0) {
          meow(`Settings never became ready; keeping the default background preset.`,
            'meowResources][restorePresetFromSettings', meowLevel.WARN);
          return;
        }
        setTimeout(() => attempt(triesLeft - 1), 60);
        return;
      }
      try {
        const raw = settings.settingsData[91].value as string;
        const parsed = Number.parseInt(raw);
        if (!Number.isNaN(parsed) && parsed >= -1 && parsed < this.presets.length) {
          this.presetIndex = parsed;
        }
      } catch (e) {
        // A missing or malformed entry just means "use the default".
        meow(`Could not restore the background preset: ${e}`, 'meowResources][restorePresetFromSettings', meowLevel.WARN);
      }
    };
    attempt(25); // ~1.5 s of patience, far more than the settings read needs.
  }

  /** Persists the active preset. */
  private savePresetToSettings() {
    try {
      getMySettings().setByIndex(91, this.presetIndex.toString());
    } catch (e) {
      meow(`Could not save the background preset: ${e}`, 'meowResources][savePresetToSettings', meowLevel.WARN);
    }
  }

  /**
   * The image to render, or undefined for a plain surface colour.
   * A custom pick always beats a preset.
   */
  get backgroundImage(): Resource | image.PixelMap | undefined {
    if (this.customImage) {
      return this.customImage;
    }
    if (this.presetIndex < 0 || this.presetIndex >= this.presets.length) {
      return undefined;
    }
    return this.presets[this.presetIndex].source;
  }

  /** True when the backdrop is the user's own file rather than a preset. */
  get isCustomBackground(): boolean {
    return this.customImage !== undefined;
  }

  /**
   * Whether text placed directly on the backdrop should be light.
   * A user's own picture has no tone on record, so it falls back to the system
   * theme rather than guessing.
   */
  get prefersLightOverlayText(): boolean {
    if (this.customImage) {
      return false;
    }
    const preset = this.presets[this.presetIndex];
    return preset !== undefined && preset.isDark;
  }

  /**
   * Switch to a bundled preset. Clears the custom file — otherwise the preset
   * would never show, since the custom pick takes precedence.
   */
  usePreset(index: number) {
    this.presetIndex = index;
    if (this.customImage) {
      this.customImage.release();
      this.customImage = undefined;
    }
    this.savePresetToSettings();
    meow(`Background preset -> ${index}.`, 'meowResources][usePreset', meowLevel.INFO);
  }

  /** Back to a plain surface colour, no image at all. */
  useNoBackground() {
    this.presetIndex = meowBackgroundMode.NONE;
    if (this.customImage) {
      this.customImage.release();
      this.customImage = undefined;
    }
    this.savePresetToSettings();
    meow(`Background disabled.`, 'meowResources][useNoBackground', meowLevel.INFO);
  }

  /**
   * Load the custom background image from path, if the user ever picked one.
   * Called on startup only — a preset needs no loading.
   */
  async loadBackgroundImage() {
    // Now that startup has settled, the settings file has been read and the
    // stored preset can be honoured.
    this.restorePresetFromSettings();

    const backgroundImage = await readBackgroundImageConcurrent(this.backgroundImagePath);
    if (!backgroundImage) {
      // Not an error: most installs never pick a file and simply use a preset.
      meow(`No custom background at ${this.backgroundImagePath}; keeping the preset.`,
        'meowResources][loadBackgroundImage', meowLevel.INFO);
      return;
    }
    setTimeout(() => {
      animateToImmediately(defaultAnimation(), () => {
        this.customImage?.release();
        this.customImage = backgroundImage;
      });
    }, 100);
  }

  /**
   * Pick background image from documents.
   */
  async pickBackgroundImageFromDocuments() {
    const result = await fileDocumentPick2Path(['*.png *.jpeg *.jpg|.png,.jpeg,.jpg'], 1);
    if (!result.succeed) {
      meow(`Failed to pick background image from documents.`, 'meowResources][pickBackgroundImageFromDocuments', meowLevel.WARN);
      return;
    }
    const path = result.sourcePaths![0];
    await fileCopy(path, this.backgroundImagePath, true);
    await this.loadBackgroundImage();
    meow(`Background image loaded from ${path}.`, 'meowResources][pickBackgroundImageFromDocuments', meowLevel.INFO);
  }

  /**
   * Pick background image from gallery.
   */
  async pickBackgroundImageFromGallery() {
    const result = await galleryPick2Path();
    if (!result.succeed) {
      meow(`Failed to pick background image from gallery.`, 'meowResources][pickBackgroundImageFromGallery', meowLevel.WARN);
      return;
    }
    const path = result.sourcePaths![0];
    await fileCopy(path, this.backgroundImagePath, true);
    await this.loadBackgroundImage();
    meow(`Background image loaded from ${path}.`, 'meowResources][pickBackgroundImageFromGallery', meowLevel.INFO);
  }
}