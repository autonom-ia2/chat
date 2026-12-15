import { validateLoggedInRoutes } from 'dashboard/helper/routeHelpers';
import { ROTAS } from '../canais/conectar/jornada';

// #3910 — quem só vê os canais e abre um endereço de adicionar ou conectar (WhatsApp, e-mail ou chat do site) vai para a
// lista de canais, que diz a quem pedir. Quem pode adicionar segue direto, como antes.

vi.mock('vue-router', async importOriginal => ({
  ...(await importOriginal()),
  useRoute: () => ({ params: {}, query: {} }),
  useRouter: () => ({ replace: vi.fn(), push: vi.fn() }),
}));
vi.mock('dashboard/store', () => ({
  default: { getters: { 'accounts/isFeatureEnabledonAccount': () => false } },
}));

const achar = (rotas, nome) => {
  const pilha = [...rotas];
  while (pilha.length) {
    const rota = pilha.shift();
    if (rota.name === nome) return rota;
    pilha.push(...(rota.children || []));
  }
  return null;
};

const usuario = (role, permissions) => ({
  accounts: [{ id: 2, status: 'active', role, permissions }],
});
const SO_VER = usuario('agent', ['inbox_view', 'custom_role']);
const ADMIN = usuario('administrator', ['administrator']);
const COM_CHAVE = usuario('agent', ['inbox_manage', 'custom_role']);
const LISTA = 'accounts/2/settings/inboxes/list?aviso=so-ver';

// Cada canal: o formulário dele na escolha e os passos da jornada.
const ENDERECOS = [
  ['WhatsApp do celular', 'settings_inboxes_page_channel', 'whatsapp_api'],
  ['WhatsApp oficial', 'settings_inboxes_page_channel', 'whatsapp'],
  ['e-mail', 'settings_inboxes_page_channel', 'email'],
  ['chat do site', 'settings_inboxes_page_channel', 'website'],
  ['a escolha do canal', 'settings_inbox_new'],
  ['Conectar', ROTAS.CONECTAR],
  ['Quem atende', ROTAS.QUEM],
  ['Pronto', ROTAS.PRONTO],
];

describe('só ver nos endereços da jornada de conectar', () => {
  let rotas;
  beforeAll(async () => {
    rotas = (await import('../inbox.routes')).default.routes;
  });
  const destino = (nome, subPage) => ({
    name: nome,
    params: { accountId: '2', inbox_id: '51', sub_page: subPage },
    meta: achar(rotas, nome).meta,
    path: '/app/accounts/2/settings/inboxes/new',
  });

  it.each(ENDERECOS)(
    '%s: quem só vê vai para a lista, com o aviso',
    (_canal, nome, subPage) => {
      expect(validateLoggedInRoutes(destino(nome, subPage), SO_VER)).toBe(
        LISTA
      );
    }
  );

  it.each(ENDERECOS)(
    '%s: quem administra ou tem inbox_manage segue direto',
    (_canal, nome, subPage) => {
      expect(validateLoggedInRoutes(destino(nome, subPage), ADMIN)).toBeNull();
      expect(
        validateLoggedInRoutes(destino(nome, subPage), COM_CHAVE)
      ).toBeNull();
    }
  );
});
