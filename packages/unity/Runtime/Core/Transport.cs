using System;
using System.Collections.Generic;
using System.Threading.Tasks;

namespace FtEngage
{
    public readonly struct EngageResponse
    {
        public EngageResponse(int status, string body)
        {
            Status = status;
            Body = body ?? "";
        }

        public int Status { get; }
        public string Body { get; }
    }

    /// <summary>Sends one request. It throws when there is no answer at all.</summary>
    public interface ITransport
    {
        Task<EngageResponse> SendAsync(string method, Uri url, IDictionary<string, string> headers, string body);
    }
}
