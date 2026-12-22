import {
  useFacebookPageConnect,
  FACEBOOK_NOT_CONFIGURED,
} from '../useFacebookPageConnect';
import { useMapGetter } from 'dashboard/composables/store';
import ChannelApi from 'dashboard/api/channels';
import { setupFacebookSdk } from 'dashboard/routes/dashboard/settings/inbox/channels/whatsapp/utils';

vi.mock('dashboard/composables/store', () => ({ useMapGetter: vi.fn() }));
vi.mock('dashboard/api/channels', () => ({
  default: { fetchFacebookPages: vi.fn() },
}));
vi.mock(
  'dashboard/routes/dashboard/settings/inbox/channels/whatsapp/utils',
  () => ({ setupFacebookSdk: vi.fn() })
);

const flushPromises = () =>
  new Promise(resolve => {
    setTimeout(resolve, 0);
  });

const createDeferred = () => {
  let resolve;
  let reject;
  const promise = new Promise((res, rej) => {
    resolve = res;
    reject = rej;
  });
  return { promise, resolve, reject };
};

const ACCOUNT_ID = 42;
const PAGES = [
  { id: 'p1', name: 'Page One', access_token: 'page-token-1' },
  { id: 'p2', name: 'Page Two', access_token: 'page-token-2', exists: true },
];

const pagesResponse = {
  data: { data: { page_details: PAGES, user_access_token: 'long-token' } },
};

// FB.login invokes its callback with the given response.
const stubLogin = response => {
  window.FB = { login: vi.fn(callback => callback(response)) };
};

const connected = {
  status: 'connected',
  authResponse: { accessToken: 'user-token' },
};

describe('useFacebookPageConnect', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    window.chatwootConfig = { fbAppId: 'fb-app', fbApiVersion: 'v22.0' };
    useMapGetter.mockReturnValue({ value: ACCOUNT_ID });
    setupFacebookSdk.mockResolvedValue();
    ChannelApi.fetchFacebookPages.mockResolvedValue(pagesResponse);
    stubLogin(connected);
  });

  it('resolves the user token and pages on a connected login', async () => {
    const { loginAndFetchPages } = useFacebookPageConnect();

    await expect(loginAndFetchPages()).resolves.toEqual({
      userAccessToken: 'long-token',
      pages: PAGES,
    });
    expect(setupFacebookSdk).toHaveBeenCalledWith('fb-app', 'v22.0');
    expect(ChannelApi.fetchFacebookPages).toHaveBeenCalledWith(
      'user-token',
      ACCOUNT_ID
    );
    expect(window.FB.login).toHaveBeenCalledWith(expect.any(Function), {
      scope:
        'pages_manage_metadata,business_management,pages_messaging,pages_show_list,pages_read_engagement',
    });
  });

  it('asks the extra scopes on top of the page scopes (Your posts #2199)', async () => {
    const { preloadSdk, login } = useFacebookPageConnect();
    await preloadSdk();

    await expect(login(['read_insights'])).resolves.toBe('user-token');
    expect(window.FB.login).toHaveBeenCalledWith(expect.any(Function), {
      scope:
        'pages_manage_metadata,business_management,pages_messaging,pages_show_list,pages_read_engagement,read_insights',
    });
  });

  it('asks again what was declined when told to (#4010)', async () => {
    const { preloadSdk, login } = useFacebookPageConnect();
    await preloadSdk();

    await login(['read_insights'], { askAgain: true });

    expect(window.FB.login.mock.calls[0][1].auth_type).toBe('rerequest');
  });

  it('resolves null when the user is not authorized', async () => {
    stubLogin({ status: 'not_authorized' });
    const { loginAndFetchPages } = useFacebookPageConnect();

    await expect(loginAndFetchPages()).resolves.toBeNull();
    expect(ChannelApi.fetchFacebookPages).not.toHaveBeenCalled();
  });

  it('resolves null on an unknown login status', async () => {
    stubLogin({ status: 'unknown' });
    const { loginAndFetchPages } = useFacebookPageConnect();

    await expect(loginAndFetchPages()).resolves.toBeNull();
  });

  it('rejects when fetching pages fails', async () => {
    ChannelApi.fetchFacebookPages.mockRejectedValue(new Error('fetch failed'));
    const { loginAndFetchPages } = useFacebookPageConnect();

    await expect(loginAndFetchPages()).rejects.toThrow('fetch failed');
  });

  it('rejects when the SDK fails to load', async () => {
    const error = new Error('script load failed');
    error.name = 'ScriptLoaderError';
    setupFacebookSdk.mockRejectedValue(error);
    const { loginAndFetchPages } = useFacebookPageConnect();

    await expect(loginAndFetchPages()).rejects.toThrow('script load failed');
  });

  it('ignores a second call while a run is in flight', async () => {
    const pending = createDeferred();
    ChannelApi.fetchFacebookPages.mockReturnValue(pending.promise);

    const { loginAndFetchPages } = useFacebookPageConnect();
    const first = loginAndFetchPages();
    const second = loginAndFetchPages();

    await expect(second).resolves.toBeNull();

    pending.resolve(pagesResponse);
    await first;
    expect(window.FB.login).toHaveBeenCalledTimes(1);
  });

  it('toggles isAuthenticating across a run', async () => {
    const pending = createDeferred();
    ChannelApi.fetchFacebookPages.mockReturnValue(pending.promise);

    const { isAuthenticating, loginAndFetchPages } = useFacebookPageConnect();
    expect(isAuthenticating.value).toBe(false);

    const result = loginAndFetchPages();
    await flushPromises();
    expect(isAuthenticating.value).toBe(true);

    pending.resolve(pagesResponse);
    await result;
    expect(isAuthenticating.value).toBe(false);
  });

  it('preloads the SDK once and reuses it for login', async () => {
    const { preloadSdk, loginAndFetchPages } = useFacebookPageConnect();

    preloadSdk();
    preloadSdk();
    await loginAndFetchPages();

    expect(setupFacebookSdk).toHaveBeenCalledTimes(1);
  });
  // #2319: without an app id FB.login never calls back, so the caller waited forever.
  it.each([undefined, ''])(
    'rejects without opening the login when fbAppId is %j',
    async fbAppId => {
      window.chatwootConfig = { fbAppId };
      const { loginAndFetchPages, login } = useFacebookPageConnect();

      await expect(loginAndFetchPages()).rejects.toMatchObject({
        name: FACEBOOK_NOT_CONFIGURED,
      });
      await expect(login(['read_insights'])).rejects.toMatchObject({
        name: FACEBOOK_NOT_CONFIGURED,
      });
      expect(setupFacebookSdk).not.toHaveBeenCalled();
      expect(window.FB.login).not.toHaveBeenCalled();
    }
  );

  // #3911: the screen needs to know what was granted before it creates a channel.
  it('tells which permissions were granted, and asks again for the declined ones', async () => {
    stubLogin({
      ...connected,
      authResponse: {
        accessToken: 'user-token',
        grantedScopes: 'pages_show_list,pages_messaging',
      },
    });
    const { loginWithPermissions } = useFacebookPageConnect();

    await expect(loginWithPermissions()).resolves.toEqual({
      token: 'user-token',
      granted: ['pages_show_list', 'pages_messaging'],
    });
    expect(window.FB.login.mock.calls[0][1]).toMatchObject({
      return_scopes: true,
    });
    expect(window.FB.login.mock.calls[0][1].auth_type).toBeUndefined();

    await loginWithPermissions({ askAgain: true });
    expect(window.FB.login.mock.calls[1][1].auth_type).toBe('rerequest');
  });

  it('does not guess the permissions when Facebook leaves them out', async () => {
    const { loginWithPermissions } = useFacebookPageConnect();

    await expect(loginWithPermissions()).resolves.toEqual({
      token: 'user-token',
      granted: null,
    });
    stubLogin({ status: 'unknown' });
    await expect(loginWithPermissions()).resolves.toBeNull();
  });

  it('opens the login right away, without waiting for the SDK', async () => {
    const pending = createDeferred();
    setupFacebookSdk.mockReturnValue(pending.promise);
    const { preloadSdk, login } = useFacebookPageConnect();
    preloadSdk();

    const token = login(['read_insights']);

    expect(window.FB.login).toHaveBeenCalledTimes(1);
    await expect(token).resolves.toBe('user-token');
  });

  it('loads the SDK again on a retry after it failed to load', async () => {
    const error = new Error('script load failed');
    error.name = 'ScriptLoaderError';
    setupFacebookSdk.mockRejectedValueOnce(error).mockResolvedValueOnce();
    const { loginAndFetchPages } = useFacebookPageConnect();

    await expect(loginAndFetchPages()).rejects.toThrow('script load failed');
    await expect(loginAndFetchPages()).resolves.toEqual({
      userAccessToken: 'long-token',
      pages: PAGES,
    });
    expect(setupFacebookSdk).toHaveBeenCalledTimes(2);
    expect(window.FB.login).toHaveBeenCalledTimes(1);
  });
});
