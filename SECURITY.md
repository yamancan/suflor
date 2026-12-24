# Security

Please report a security problem privately and not in an issue: on GitHub open **Security**, then **Report a vulnerability**. Say what happens, how to repeat it and which commit you used. Never send a real key or a recording of a real call.

The newest commit on `main` is the one that gets fixes.

What matters most here: a key or what was said in a call reaching somebody it should not, words from a call or a brief making a program on the Mac do something, and listening without the user having chosen a meeting.

Known: a build of your own is signed without a certificate, so another program on the same Mac can take its name and, with it, its permissions and keys. To sign with a certificate you have, build with `CODESIGN_IDENTITY="its name" ./build.sh`.
