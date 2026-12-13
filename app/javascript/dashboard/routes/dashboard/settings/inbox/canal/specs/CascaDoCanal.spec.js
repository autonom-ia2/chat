// #3776 — a moldura da tela do canal: o topo enxuto das partes nunca esconde o passo para resolver, e no celular as
// partes ficam num controle só, que abre, fecha e avisa quando outra parte precisa de atenção.
import { mount } from '@vue/test-utils';
import { createRouter, createMemoryHistory } from 'vue-router';
import TopoDoCanal from '../TopoDoCanal.vue';
import TrocarDeParte from '../TrocarDeParte.vue';
import { partesDoCanal } from '../partesDoCanal';

const vazio = { template: '<div />' };
const roteador = () =>
  createRouter({
    history: createMemoryHistory(),
    routes: [
      {
        path: '/app/accounts/:accountId/settings/inboxes/list',
        name: 'settings_inbox_list',
        component: vazio,
      },
      {
        path: '/app/accounts/:accountId/inbox/:inbox_id',
        name: 'inbox_dashboard',
        component: vazio,
      },
      {
        path: '/app/accounts/:accountId/settings/inboxes/:inboxId/:tab?',
        name: 'settings_inbox_show',
        component: vazio,
      },
    ],
  });

const celular = {
  id: 7,
  name: 'Loja Centro',
  channel_type: 'Channel::Api',
  waha_provider: 'waha',
  phone_number: '+5511987654321',
};

const montarTopo = async props => {
  const router = roteador();
  await router.push('/app/accounts/1/settings/inboxes/7/horario');
  return mount(TopoDoCanal, {
    props: { caixa: celular, agora: 1_000_000, ...props },
    global: {
      plugins: [router],
      mocks: { $t: key => key },
      stubs: { PedirAjudaAEquipe: true, NumeroComBandeira: true },
    },
  });
};

describe('TopoDoCanal enxuto', () => {
  it('is one line with back, name, badge and an icon link to the conversations', async () => {
    const topo = await montarTopo({ estado: 'funcionando', enxuto: true });

    expect(topo.find('[data-topo-enxuto]').exists()).toBe(true);
    expect(topo.find('[data-heroi]').exists()).toBe(false);
    expect(topo.get('[data-titulo-da-tela]').text()).toBe('Loja Centro');
    expect(topo.get('[data-voltar]').attributes('aria-label')).toBe(
      'CANAIS_DE_ATENDIMENTO.CANAL.VOLTAR'
    );
    expect(topo.get('[data-ver-conversas]').attributes('aria-label')).toBe(
      'CANAIS_DE_ATENDIMENTO.CONECTAR.PRONTO.VER_CONVERSAS'
    );
    expect(topo.get('[data-ver-conversas]').attributes('href')).toBe(
      '/app/accounts/1/inbox/7'
    );
    expect(topo.find('[data-problema]').exists()).toBe(false);
  });

  it('keeps the problem card with its step below the slim line', async () => {
    const topo = await montarTopo({
      estado: 'caiu',
      enxuto: true,
      podeConectar: true,
    });

    expect(topo.find('[data-topo-enxuto]').exists()).toBe(true);
    expect(topo.find('[data-problema]').exists()).toBe(true);
    await topo.get('[data-resolver]').trigger('click');
    expect(topo.emitted('resolver')).toEqual([
      [
        {
          name: 'settings_inbox_show',
          params: { inboxId: 7, tab: 'connection' },
        },
      ],
    ]);
  });

  it('tells who only views whom to ask, also in the slim top', async () => {
    const topo = await montarTopo({
      estado: 'caiu',
      enxuto: true,
      podeConectar: false,
      quemResolve: 'Ana Souza',
    });

    expect(topo.get('[data-sem-permissao]').text()).toBe(
      'CANAIS_DE_ATENDIMENTO.CANAL.QUEM_RESOLVE'
    );
    expect(topo.find('[data-resolver]').exists()).toBe(false);
  });

  // #3850: o "Escrever para X" vem no próprio cartão, logo abaixo de "fale com X".
  it('puts the ready email to the admin inside the problem card', async () => {
    const topo = await montarTopo({
      estado: 'caiu',
      enxuto: true,
      podeConectar: false,
      quemResolve: 'Ana Souza',
      pedido: { nome: 'Ana', endereco: 'mailto:ana@exemplo.test' },
    });

    const link = topo.get('[data-problema] [data-pedir-ao-admin]');
    expect(link.attributes('href')).toBe('mailto:ana@exemplo.test');
  });

  it('does not offer the email to who can fix it', async () => {
    const topo = await montarTopo({
      estado: 'caiu',
      enxuto: true,
      podeConectar: true,
      pedido: { nome: 'Ana', endereco: 'mailto:ana@exemplo.test' },
    });

    expect(topo.find('[data-pedir-ao-admin]').exists()).toBe(false);
  });

  // #3850: no celular, o atalho do canto diz "Conversas" escrito, e o nome acessível contém o que se lê.
  it('labels the conversations shortcut on the overview with a problem', async () => {
    const topo = await montarTopo({ estado: 'caiu', podeConectar: true });

    const atalho = topo.get('[data-ver-conversas]');
    expect(atalho.text()).toContain(
      'CANAIS_DE_ATENDIMENTO.CANAL.CONVERSAS_CURTO'
    );
    expect(atalho.attributes('aria-label')).toBe(
      'CANAIS_DE_ATENDIMENTO.CONECTAR.PRONTO.VER_CONVERSAS'
    );
  });

  it('keeps the full hero on the overview', async () => {
    const topo = await montarTopo({ estado: 'caiu', podeConectar: true });

    expect(topo.find('[data-heroi]').exists()).toBe(true);
    expect(topo.find('[data-topo-enxuto]').exists()).toBe(false);
    expect(topo.find('[data-problema]').exists()).toBe(true);
  });
});

describe('TrocarDeParte', () => {
  const partes = partesDoCanal([
    'connection',
    'collaborators',
    'business-hours',
    'inbox-settings',
  ]);

  const montarTroca = async (props = {}) => {
    const router = roteador();
    await router.push('/app/accounts/1/settings/inboxes/7/horario');
    return mount(TrocarDeParte, {
      attachTo: document.body,
      props: {
        partes,
        atual: 'horario',
        destino: chave => ({
          name: 'settings_inbox_show',
          params: { accountId: 1, inboxId: 7, tab: chave },
        }),
        ...props,
      },
      global: { plugins: [router], mocks: { $t: key => key } },
    });
  };

  it('shows the current part and opens every part below it', async () => {
    const troca = await montarTroca();
    const botao = troca.get('[data-abrir-partes]');

    expect(troca.get('[data-parte-atual]').text()).toBe(
      'CANAIS_DE_ATENDIMENTO.CANAL.PARTES.horario.NOME'
    );
    expect(botao.attributes('aria-expanded')).toBe('false');
    expect(troca.get('[data-menu-das-partes]').isVisible()).toBe(false);

    await botao.trigger('click');
    expect(botao.attributes('aria-expanded')).toBe('true');
    expect(troca.get('[data-menu-das-partes]').isVisible()).toBe(true);
    expect(troca.findAll('[data-parte]')).toHaveLength(partes.length);
    expect(troca.get('[aria-current="page"]').attributes('data-parte')).toBe(
      'horario'
    );
    troca.unmount();
  });

  it('closes on Esc and gives the focus back to the button', async () => {
    const troca = await montarTroca();
    const botao = troca.get('[data-abrir-partes]');
    await botao.trigger('click');

    await troca.get('[data-parte="quem-atende"]').trigger('keydown.esc');
    expect(botao.attributes('aria-expanded')).toBe('false');
    expect(document.activeElement).toBe(botao.element);
    troca.unmount();
  });

  it('closes when another part opens', async () => {
    const troca = await montarTroca();
    await troca.get('[data-abrir-partes]').trigger('click');

    await troca.setProps({ atual: 'quem-atende' });
    expect(troca.get('[data-abrir-partes]').attributes('aria-expanded')).toBe(
      'false'
    );
    troca.unmount();
  });

  it('marks the closed button when another part needs the person', async () => {
    const comAviso = await montarTroca({
      pontos: { 'depois-de-24-horas': 'ambar' },
    });
    expect(comAviso.get('[data-ponto-de-outra]').text()).toBe(
      'CANAIS_DE_ATENDIMENTO.CANAL.MENU.OUTRA_AMBAR'
    );

    // A parte aberta e a Visão geral não marcam o botão: o problema do canal já está no cartão do topo, logo acima.
    const jaNoTopo = await montarTroca({
      pontos: { horario: 'ambar', 'visao-geral': 'vermelho' },
    });
    expect(jaNoTopo.find('[data-ponto-de-outra]').exists()).toBe(false);
    comAviso.unmount();
    jaNoTopo.unmount();
  });

  it('opens a list that exists, and gives the reason of a dot in words', async () => {
    const troca = await montarTroca({
      pontos: { 'visao-geral': 'vermelho' },
    });
    const botao = troca.get('[data-abrir-partes]');
    const lista = document.getElementById(botao.attributes('aria-controls'));

    expect(lista).not.toBeNull();
    expect(lista.matches('[data-menu-das-partes]')).toBe(true);
    expect(troca.get('[data-motivo="vermelho"]').text()).toBe(
      'CANAIS_DE_ATENDIMENTO.CANAL.MENU.MOTIVO_VERMELHO'
    );
    troca.unmount();
  });

  it('tells who only views the state, not that the problem needs them', async () => {
    const troca = await montarTroca({
      pontos: { 'visao-geral': 'vermelho' },
      soVer: true,
    });
    expect(troca.get('[data-motivo="vermelho"]').text()).toBe(
      'CANAIS_DE_ATENDIMENTO.CANAL.MENU.MOTIVO_VERMELHO_SO_VER'
    );
    troca.unmount();
  });

  it('gives the focus back to the button when the open part is chosen again', async () => {
    const troca = await montarTroca();
    const botao = troca.get('[data-abrir-partes]');
    await botao.trigger('click');

    const atual = troca.get('[data-parte="horario"]');
    atual.element.focus();
    await atual.trigger('click');
    expect(botao.attributes('aria-expanded')).toBe('false');
    expect(document.activeElement).toBe(botao.element);
    troca.unmount();
  });
});
