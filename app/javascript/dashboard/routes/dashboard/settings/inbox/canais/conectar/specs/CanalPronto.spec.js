import { mount, flushPromises } from '@vue/test-utils';
import CanalPronto from '../CanalPronto.vue';
import InboxMembersAPI from 'dashboard/api/inboxMembers';
import { guardarVolta } from 'dashboard/routes/dashboard/autonomia/agentes/utils/voltaAoAgente';
import { ehRotaDaJornada, jornadaLigadaNaRota } from '../jornada';
import { CANAL, EU, criarLoja, destino, global } from './apoio';

// #3651 — Pronto: o que ficou ligado e um botão principal. Sem o QR Code lido, a tela diz o passo que falta.

vi.mock('vue-i18n', async () => {
  const { traduzir } = await import('./apoio');
  return { useI18n: () => ({ t: traduzir, locale: { value: 'pt_BR' } }) };
});

const { rota } = vi.hoisted(() => ({
  rota: {
    name: 'settings_inboxes_pronto',
    params: { accountId: '7', inbox_id: '42' },
    query: {},
  },
}));
vi.mock('vue-router', () => ({
  useRoute: () => rota,
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
}));
vi.mock('dashboard/api/inboxMembers', () => ({
  default: { show: vi.fn() },
}));

const estado = { flag: true };
const montar = async (stubs = {}) => {
  const wrapper = mount(CanalPronto, {
    global: global(criarLoja(estado), stubs),
  });
  await flushPromises();
  return wrapper;
};

describe('CanalPronto', () => {
  beforeEach(() => {
    estado.caixas = [{ ...CANAL }];
    InboxMembersAPI.show.mockReset();
    InboxMembersAPI.show.mockResolvedValue({
      data: { payload: [{ id: 2, name: 'Bruno Lima' }, EU] },
    });
  });

  it('conectado: os três passos feitos, o resumo e "Ver as conversas" como botão principal', async () => {
    const wrapper = await montar();
    expect(wrapper.find('h1').text()).toBe(
      'Pronto. Seu WhatsApp já atende por aqui'
    );
    expect(wrapper.findAll('[data-passo="feito"]')).toHaveLength(3);
    expect(wrapper.find('[data-passo-no-celular]').text()).toBe(
      'Os 3 passos estão feitos'
    );
    const resumo = wrapper.find('[data-resumo]').text();
    expect(resumo).toContain('Vendas');
    expect(resumo).toContain('+55 11 90000-0001');
    expect(resumo).toContain('Você e Bruno Lima');
    expect(destino(wrapper.find('[data-ver-conversas]'))).toEqual({
      name: 'inbox_dashboard',
      params: { accountId: 7, inbox_id: 42 },
    });
    expect(destino(wrapper.find('[data-outro-canal]')).name).toBe(
      'settings_inbox_new'
    );
    expect(destino(wrapper.find('[data-proximo="ANTIGAS"]')).params.tab).toBe(
      'connection'
    );
    expect(wrapper.text()).not.toContain('aixa de entrada');
  });

  // #4066
  it('WhatsApp conectado a pedido de um agente: o botão principal volta para ele, com o canal conectado', async () => {
    guardarVolta({ conta: 7, passo: 'conectar', id: 5, nome: 'Clara' });
    const volta = {
      name: 'autonomia_agent_panel',
      params: { accountId: '7', agentId: 5 },
      query: { opcao: 'seguro', conectou: 42 },
    };
    const doCelular = await montar();
    expect(destino(doCelular.get('[data-voltar-ao-agente]'))).toEqual(volta);

    estado.caixas = [
      { id: 42, name: 'Oficial', channel_type: 'Channel::Whatsapp' },
    ];
    const wrapper = await montar();
    expect(destino(wrapper.get('[data-voltar-ao-agente]'))).toEqual(volta);
    expect(wrapper.find('[data-ver-conversas]').exists()).toBe(true);
    expect(wrapper.find('[data-outro-canal]').exists()).toBe(false);
    window.sessionStorage.clear();
  });

  it('Instagram: o Pronto do Instagram, com quem atende', async () => {
    estado.caixas = [
      { id: 42, name: 'lojaexemplo', channel_type: 'Channel::Instagram' },
    ];
    const wrapper = await montar({
      ProntoDaMeta: {
        props: ['caixa', 'quemAtende', 'semEquipe'],
        template:
          '<section data-pronto-da-meta :data-sem-equipe="String(semEquipe)">{{ quemAtende }}</section>',
      },
    });
    const pronto = wrapper.find('[data-pronto-da-meta]');
    expect(pronto.text()).toBe('Você e Bruno Lima');
    expect(pronto.attributes('data-sem-equipe')).toBe('false');
    expect(wrapper.find('[data-resumo]').exists()).toBe(false);
  });

  it('conectado sem ninguém marcado: não diz que está pronto, e o botão principal leva a "Quem atende"', async () => {
    InboxMembersAPI.show.mockResolvedValue({ data: { payload: [] } });
    const wrapper = await montar();
    expect(wrapper.find('h1').text()).toBe(
      'Quase lá. Falta escolher quem atende'
    );
    expect(wrapper.findAll('[data-passo="falta"]')).toHaveLength(1);
    expect(wrapper.find('[data-sem-equipe]').text()).toContain(
      'Ninguém da equipe está marcado neste canal'
    );
    expect(destino(wrapper.find('[data-escolher-quem-atende]')).name).toBe(
      'settings_inboxes_quem_atende'
    );
    expect(wrapper.find('[data-proximos]').exists()).toBe(true);
  });

  it('sem o QR Code lido: a última etapa não ganha o ✓ e o botão principal volta ao QR Code', async () => {
    estado.caixas = [{ ...CANAL, waha_nunca_conectada: true }];
    const wrapper = await montar();
    expect(wrapper.find('h1').text()).toBe('Quase lá. Falta ler o QR Code');
    expect(wrapper.text()).toContain('Falta só ler o QR Code.');
    // "Conectar" ficou para trás sem estar feito: ganha o aviso, não o ✓.
    expect(wrapper.findAll('[data-passo="feito"]')).toHaveLength(1);
    expect(wrapper.findAll('[data-passo="falta"]')).toHaveLength(1);
    expect(wrapper.find('[data-falta-no-celular]').text()).toContain(
      'Falta 1 passo: Conectar'
    );
    // Com um passo para trás, o celular diz só o que falta, sem "Passo 3 de 3 · Pronto" junto.
    expect(wrapper.find('[data-passo-no-celular]').exists()).toBe(false);
    expect(wrapper.find('[data-falta-o-qr]').text()).toContain(
      'toque em Ler o QR Code agora'
    );
    expect(destino(wrapper.find('[data-ler-agora]')).name).toBe(
      'settings_inboxes_conectar'
    );
    expect(destino(wrapper.find('[data-ir-para-canais]')).name).toBe(
      'settings_inbox_list'
    );
    expect(wrapper.find('[data-ver-conversas]').exists()).toBe(false);
    expect(wrapper.find('[data-proximos]').exists()).toBe(false);
  });

  it('número bloqueado ou conexão em conserto: não manda ler o QR Code, leva à conexão do canal', async () => {
    estado.caixas = [
      { ...CANAL, waha_desconectada: true, waha_motivo: 'engine_issue' },
    ];
    const wrapper = await montar();
    expect(wrapper.find('h1').text()).toBe(
      'O WhatsApp deste canal ainda não conectou'
    );
    // O subtítulo não manda ler o QR Code: diz que aqui ele não resolve.
    expect(wrapper.text()).toContain('ler o QR Code não resolve');
    expect(wrapper.find('[data-falta-o-qr]').exists()).toBe(false);
    expect(wrapper.find('[data-conexao-parada]').text()).toContain(
      'Toque em Ver o que falta'
    );
    const ver = wrapper.find('[data-ler-agora]');
    expect(ver.text()).toBe('Ver o que falta');
    expect(destino(ver).name).toBe('settings_inboxes_conectar');
  });

  it('número bloqueado: a tela não diz "quase lá" e o aviso aponta o botão dela', async () => {
    estado.caixas = [
      { ...CANAL, waha_desconectada: true, waha_motivo: 'banned' },
    ];
    const wrapper = await montar();
    expect(wrapper.find('h1').text()).toBe('O WhatsApp bloqueou este número');
    expect(wrapper.text()).toContain(
      'As mensagens só chegam depois que o bloqueio acabar.'
    );
    expect(wrapper.find('[data-conexao-parada]').text()).toContain(
      'Toque em Ver o que fazer'
    );
    expect(wrapper.find('[data-ler-agora]').text()).toBe('Ver o que fazer');
  });

  it('se a equipe do canal não carregar, o resumo segue sem a linha de quem atende', async () => {
    InboxMembersAPI.show.mockRejectedValue(new Error('rede'));
    const wrapper = await montar();
    expect(wrapper.find('[data-quem]').exists()).toBe(false);
    expect(wrapper.find('[data-resumo]').text()).toContain('Vendas');
  });
});

describe('ehRotaDaJornada', () => {
  it('só as telas da jornada dos dois WhatsApp ficam sem o trilho antigo', () => {
    const rotaDe = (name, params = {}) => ({ name, params });
    expect(ehRotaDaJornada(rotaDe('settings_inboxes_conectar'))).toBe(true);
    expect(ehRotaDaJornada(rotaDe('settings_inboxes_quem_atende'))).toBe(true);
    expect(ehRotaDaJornada(rotaDe('settings_inboxes_pronto'))).toBe(true);
    expect(
      ehRotaDaJornada(
        rotaDe('settings_inboxes_page_channel', { sub_page: 'whatsapp_api' })
      )
    ).toBe(true);
    // #3651 PR 2: o formulário do WhatsApp oficial também.
    expect(
      ehRotaDaJornada(
        rotaDe('settings_inboxes_page_channel', { sub_page: 'whatsapp' })
      )
    ).toBe(true);
    expect(
      ehRotaDaJornada(
        rotaDe('settings_inboxes_page_channel', { sub_page: 'telegram' })
      )
    ).toBe(false);
    expect(ehRotaDaJornada(rotaDe('settings_inboxes_add_agents'))).toBe(false);
  });
});

describe('jornadaLigadaNaRota', () => {
  const rotaDe = (name, params = {}) => ({ name, params });
  const so = flag => nome => nome === flag;

  it('cada formulário segue a flag do seu WhatsApp', () => {
    const oficial = rotaDe('settings_inboxes_page_channel', {
      sub_page: 'whatsapp',
    });
    const celular = rotaDe('settings_inboxes_page_channel', {
      sub_page: 'whatsapp_api',
    });
    expect(
      jornadaLigadaNaRota(oficial, so('conectar_whatsapp_oficial_novo'))
    ).toBe(true);
    expect(jornadaLigadaNaRota(oficial, so('conectar_whatsapp_novo'))).toBe(
      false
    );
    expect(jornadaLigadaNaRota(celular, so('conectar_whatsapp_novo'))).toBe(
      true
    );
    expect(
      jornadaLigadaNaRota(celular, so('conectar_whatsapp_oficial_novo'))
    ).toBe(false);
  });

  it('Quem atende e Pronto servem aos dois', () => {
    const quem = rotaDe('settings_inboxes_quem_atende');
    expect(jornadaLigadaNaRota(quem, so('conectar_whatsapp_novo'))).toBe(true);
    expect(
      jornadaLigadaNaRota(quem, so('conectar_whatsapp_oficial_novo'))
    ).toBe(true);
    expect(jornadaLigadaNaRota(quem, () => false)).toBe(false);
  });
});
