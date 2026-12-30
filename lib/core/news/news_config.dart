/// The id the publisher signs this application's feed for (`app` in its
/// `app.json`): a feed signed for another id is refused.
const newsAppId = 'logit-for-lubelogger';

/// Hosts a post of the feed may link to; a subdomain of one is allowed too.
const newsLinkHosts = {
  'github.com',
  'lubelogger.com',
  'play.google.com',
  'doyouhost.dev',
};
