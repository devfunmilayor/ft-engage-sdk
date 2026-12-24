using System;
using System.Globalization;
using System.IO;
using UnityEngine;
using UnityEngine.SceneManagement;

namespace FtEngage
{
    /// <summary>Starts the client, flushes on a timer and follows the app being paused.</summary>
    public sealed class FtEngageUnity : MonoBehaviour
    {
        private const float FlushSeconds = 10f;

        private static FtEngageUnity instance;
        private EngageClient client;
        private float since;
        private bool scenes;

        public static EngageClient Client => instance == null ? null : instance.client;

        /// <summary>Call from the main thread, once. With trackScenes each scene is recorded as a screen.</summary>
        public static EngageClient Init(EngageConfig config, bool trackScenes = true)
        {
            if (instance != null) return instance.client;
            if (config.Platform == null) config.Platform = PlatformName(Application.platform);
            if (config.AppVersion == null) config.AppVersion = Application.version;
            if (config.AppId == null && !string.IsNullOrEmpty(Application.identifier)) config.AppId = Application.identifier;
            if (config.DeviceModel == null) config.DeviceModel = Short(SystemInfo.deviceModel, 64);
            if (config.Locale == null) config.Locale = Short(CultureInfo.CurrentCulture.Name, 16);
            var store = new FileStore(Path.Combine(Application.persistentDataPath, "ft_engage"));
            var made = new EngageClient(config, store, new UnityWebRequestTransport());
            var host = new GameObject("FtEngage");
            DontDestroyOnLoad(host);
            instance = host.AddComponent<FtEngageUnity>();
            instance.client = made;
            instance.scenes = trackScenes;
            if (trackScenes) SceneManager.activeSceneChanged += instance.SceneChanged;
            made.Start();
            if (trackScenes) made.Screen(Short(SceneManager.GetActiveScene().name, 128));
            return made;
        }

        private static string PlatformName(RuntimePlatform platform)
        {
            switch (platform)
            {
                case RuntimePlatform.Android: return "android";
                case RuntimePlatform.IPhonePlayer: return "ios";
                case RuntimePlatform.WebGLPlayer: return "web";
                default: throw new InvalidOperationException("Set EngageConfig.Platform to ios, android or web to run here.");
            }
        }

        private static string Short(string value, int length) => string.IsNullOrEmpty(value) ? null : value.Length <= length ? value : value.Substring(0, length);

        private void SceneChanged(Scene from, Scene to) => client.Screen(Short(to.name, 128));

        private void Update()
        {
            client.Tick();
            since += Time.unscaledDeltaTime;
            if (since < FlushSeconds) return;
            since = 0;
            _ = client.FlushAsync();
        }

        private void OnApplicationPause(bool paused)
        {
            if (client == null) return;
            if (paused) client.Background();
            else client.Foreground();
        }

        private void OnDestroy()
        {
            if (scenes) SceneManager.activeSceneChanged -= SceneChanged;
            if (instance == this) instance = null;
        }
    }
}
