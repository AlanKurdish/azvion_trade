import axios from 'axios';

const api = axios.create({
  baseURL: '/api',
  headers: { 'Content-Type': 'application/json' },
});

api.interceptors.request.use((config) => {
  const token = localStorage.getItem('admin_token');
  if (token) {
    config.headers.Authorization = `Bearer ${token}`;
  }
  return config;
});

let renewing: Promise<boolean> | null = null;

/** Gets a new login token with the saved refresh token. Calls made at the same time share one request. */
export function renewLogin(): Promise<boolean> {
  renewing ??= (async () => {
    const refreshToken = localStorage.getItem('admin_refresh_token');
    if (!refreshToken) return false;
    try {
      const { data } = await axios.post('/api/auth/refresh', { refreshToken });
      localStorage.setItem('admin_token', data.accessToken);
      localStorage.setItem('admin_refresh_token', data.refreshToken);
      return true;
    } catch {
      return false;
    }
  })().finally(() => { renewing = null; });
  return renewing;
}

api.interceptors.response.use(
  (res) => res,
  async (error) => {
    if (error.response?.status === 401 && localStorage.getItem('admin_refresh_token')) {
      if (await renewLogin()) {
        error.config.headers.Authorization = `Bearer ${localStorage.getItem('admin_token')}`;
        return axios(error.config);
      }
      localStorage.clear();
      window.location.href = '/';
    }
    return Promise.reject(error);
  }
);

export default api;
