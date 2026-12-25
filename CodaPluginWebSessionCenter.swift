let response = try await network.request(
    urlString: url,
    method: method,
    headers: headers,
    body: bodyData,
    timeout: timeout
)

let responseHeaders = response.headers
let responseText = response.text
let responseBytes = Array(response.data)

let cookieValues = response.headers.first {
    $0.key.caseInsensitiveCompare("Set-Cookie") == .orderedSame
}.map {
    [$0.value]
} ?? []
