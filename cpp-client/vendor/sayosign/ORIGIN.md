SayoSign C signing and archive sources from commit
`69fb936b56992dc6d287c0fce56408de76374344` by Asuka4scape-team and contributors.

The upstream GPL-3.0 license is included in this directory. The iOS build
links the signing core and uses Apple's Security framework for private-key
operations. The application code does not enable tweak injection or container
features.

Dou Lite's ZIP extraction limits archive size and file count and rejects
symbolic links. Dou Lite's update packages contain regular files only.
Wildcard signing keeps the App ID prefix declared by the provisioning profile.

https://github.com/Asuka4scape-team/SayoSign/tree/69fb936b56992dc6d287c0fce56408de76374344
