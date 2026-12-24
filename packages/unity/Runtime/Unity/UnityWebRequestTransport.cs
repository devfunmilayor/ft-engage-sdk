using System;
using System.Collections.Generic;
using System.Text;
using System.Threading.Tasks;
using UnityEngine.Networking;

namespace FtEngage
{
    public sealed class UnityWebRequestTransport : ITransport
    {
        public Task<EngageResponse> SendAsync(string method, Uri url, IDictionary<string, string> headers, string body)
        {
            var done = new TaskCompletionSource<EngageResponse>();
            var request = new UnityWebRequest(url, method) { downloadHandler = new DownloadHandlerBuffer(), timeout = 20, redirectLimit = 0 };
            if (body != null) request.uploadHandler = new UploadHandlerRaw(Encoding.UTF8.GetBytes(body));
            foreach (var header in headers) request.SetRequestHeader(header.Key, header.Value);
            request.SendWebRequest().completed += _ =>
            {
                if (request.responseCode == 0) done.SetException(new InvalidOperationException(request.error));
                else done.SetResult(new EngageResponse((int)request.responseCode, request.downloadHandler.text));
                request.Dispose();
            };
            return done.Task;
        }
    }
}
