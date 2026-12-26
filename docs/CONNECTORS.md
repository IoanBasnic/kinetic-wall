# Connectors

A connector looks into another place for wallpapers. You pick a video, KineticWall downloads it into your library, and from then on it works without the internet.

| Connector | What you need |
|---|---|
| [NASA](#nasa) | Nothing |
| [Pixabay](#pixabay) | Your own free key |
| [S3 storage](#s3-storage) | The name of the bucket, and a key unless it is public |
| [Web API](#web-api) | An address, and a key if the API wants one |

## What happens with your keys

- They are in the keychain of your Mac, all in one entry called "KineticWall connectors". They are in no file and in no log.
- A key is only sent to the server that it belongs to. If that server sends a request on to another one, the key doesn't go along.
- The secret key of S3 storage is never sent at all. It only signs the requests.
- Unencrypted addresses (`http://`) work only in your own network. macOS blocks them everywhere else.
- After an update of KineticWall, macOS asks once for your password, because it doesn't know the new version yet. Choose "Always Allow".

## NASA

NASA's [Image and Video Library](https://images.nasa.gov), without an account. The app offers each video in several sizes and suggests the best one below 300 MB.

NASA's videos are usually free of copyright, but not always: some contain material of others, which the description then says. NASA asks to be named as the source and doesn't endorse anything that uses its videos.

## Pixabay

Free stock videos. [Create a free account](https://pixabay.com/api/docs/), copy the key that this page shows after signing in, and paste it into the app.

KineticWall follows the rules of Pixabay: it shows where the videos come from, keeps each answer for a day, and downloads only what you pick.

**Why there is no Pexels:** its terms don't allow wallpaper apps.

## S3 storage

Your own videos at Amazon S3, or at any provider that speaks the same language. The app shows all MP4, MOV and M4V files. If a picture has the same name, such as `Lake.jpg` next to `Lake.mp4`, it appears in the grid. Otherwise the first picture of the video does.

| Provider | Address | Region |
|---|---|---|
| Amazon S3 | Leave it empty | The one of the bucket, for example `eu-central-1` |
| Cloudflare R2 | `https://<account>.r2.cloudflarestorage.com` | `auto` |
| Backblaze B2 | `https://s3.<region>.backblazeb2.com` | The one in the address, for example `eu-central-003` |
| MinIO and others at home | For example `http://nas.local:9000` | Usually `us-east-1` |

**Use a key that can only read this one bucket.** At Amazon, this policy is enough:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {"Effect": "Allow", "Action": "s3:ListBucket", "Resource": "arn:aws:s3:::my-wallpapers"},
    {"Effect": "Allow", "Action": "s3:GetObject", "Resource": "arn:aws:s3:::my-wallpapers/*"}
  ]
}
```

A public bucket needs no key, as long as it lets everyone list its files.

## Web API

Works with any address that answers with JSON: a file on your web server, an API of your own behind a gateway, or one of somebody else.

### The format

```json
{
  "wallpapers": [
    {
      "video": "https://example.com/videos/lake.mp4",
      "title": "Lake",
      "creator": "Ada",
      "about": "A quiet morning",
      "picture": "lake.jpg",
      "page": "https://example.com/lake",
      "width": 3840,
      "height": 2160,
      "duration": 12.5
    }
  ],
  "next": "?page=2"
}
```

Only `video` is needed. Addresses can be relative to the address of the list. `picture` is a small picture for the grid, `page` a website about the video, `duration` is in seconds, and `next` is the address of the next page. The answer can also be nothing but the list: `[{"video": "…"}, …]`.

### Search and pages

Write these into the address where the API expects them:

| Placeholder | Replaced by |
|---|---|
| `{search}` | What you type into the search field. Without it, the app searches what it has loaded |
| `{page}` | The number of the page: 1, 2, 3 and so on, until a page is empty |
| `{key}` | Your key, for an API that wants it in the address |

For example `https://api.example.com/v1/videos?q={search}&page={page}`.

### The key

By default, it is sent as `Authorization: Bearer <key>`. If the API wants a header of its own, enter its name. Amazon's API Gateway, for example, expects `x-api-key`. With `{key}` in the address, no header is sent.

### Other names

If you can't change the API, tell the app what it calls things, under "Names of the Fields". A dot leads into a field, and a number picks an entry of a list. For this answer

```json
{"data": {"items": [{"name": "Lake", "files": [{"url": "https://example.com/lake.mp4"}], "author": {"name": "Ada"}}]}}
```

enter `data.items` for the list, `files.0.url` for the video, `name` for the title and `author.name` for the creator.

## Adding another service

A connector is one type that answers three questions. This is all of it:

```swift
nonisolated struct ExampleConnector: Connector {
    let key: String
    var web = Web()

    /// What is there? `page` is what the last answer named as `next`.
    @concurrent func wallpapers(matching text: String, page: String?) async throws -> RemotePage { … }

    /// In which versions can it be downloaded? The best one first.
    @concurrent func files(of wallpaper: RemoteWallpaper) async throws -> [RemoteFile] { … }

    /// What can be watched before downloading it?
    @concurrent func preview(of wallpaper: RemoteWallpaper) async throws -> URL? { … }
}
```

1. Read the terms of the service first. Some don't allow wallpaper apps, or want to be named. Write down what you found in [FINDINGS.md](FINDINGS.md).
2. Write the type in `KineticWall/Connectors`. Make all requests through `web`: it leaves no traces, keeps keys away from other servers, and turns errors into sentences that help. `NASAConnector` is a good example.
3. Add a case to `Service`, and what it is called to `ConnectorText.swift`. The compiler shows every place that is still missing. The names of the cases are stored and must never change.
4. If it needs more than a key, add its fields to `ConnectionForm`.
5. Test it with `PretendWeb` and a shortened real answer. No test uses the internet.

Searching, pages, pictures, downloads, retries, the keychain and the pages of the app are the same for all connectors, so there is nothing to do for them.
