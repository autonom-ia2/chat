// #3762 — o mesmo número em outro canal: quem muda vai direto ao Apagar de cada canal; quem só vê pede para apagar com o
// e-mail pronto e pode abrir o outro canal para ler.
import { mount, RouterLinkStub } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import AvisosDoCelular from '../AvisosDoCelular.vue';

withFullI18n('pt_BR');

vi.mock('dashboard/composables/useAccount', async () => {
  const { ref } = await import('vue');
  return { useAccount: () => ({ currentAccount: ref({ timezone: 'UTC' }) }) };
});

const AGORA = Date.parse('2026-12-14T12:00:00Z');
const montar = (outros, { provide = {}, onde = 'topo' } = {}) =>
  mount(AvisosDoCelular, {
    props: {
      estado: { same_number_inboxes: outros },
      agora: AGORA,
      contaId: '7',
      caixa: { id: 4, name: 'WhatsApp oficial Loja' },
      onde,
    },
    global: {
      provide,
      stubs: {
        RouterLink: RouterLinkStub,
        PedirAjudaAEquipe: {
          props: ['motivo', 'prefixo'],
          template:
            '<button data-pedir-ajuda>{{ prefixo }}.{{ motivo }}</button>',
        },
      },
    },
  });
const aviso = wrapper => wrapper.find('[data-aviso-mesmo-numero]');

const rotulos = quadro =>
  quadro
    .findAllComponents(RouterLinkStub)
    .map(link => link.attributes('aria-label'));
const sinais = quadro =>
  quadro.findAll('[data-sinal-do-canal]').map(sinal => sinal.text());
const MAIS_AJUSTES = id => ({
  name: 'settings_inbox_show',
  params: { accountId: '7', inboxId: id, tab: 'mais-ajustes' },
});

describe('AvisosDoCelular: o mesmo número em outro canal (#3762, #3886)', () => {
  it('um canal: abre direto no Apagar e diz o que se perde', () => {
    const quadro = aviso(
      montar([{ id: 12, nome: 'Loja Sul', ultima_conversa_em: null }])
    );
    expect(quadro.text()).toContain(
      'Este número também está num WhatsApp do celular'
    );
    expect(quadro.text()).toContain(
      'O outro não tem conversa: toque nele para apagar.'
    );
    const links = quadro.findAllComponents(RouterLinkStub);
    expect(rotulos(quadro)).toEqual(['Abrir Loja Sul']);
    expect(links[0].props('to')).toEqual({
      ...MAIS_AJUSTES(12),
      query: { apagar: '1' },
    });
    expect(quadro.find('[data-o-que-se-perde]').text()).toBe(
      'Nenhuma conversa some ao apagar.'
    );
    expect(quadro.find('[data-sugerido-para-apagar]').exists()).toBe(false);
  });

  it('vários: o sem uso primeiro, sugerido, e só ele abre no Apagar em destaque', () => {
    const quadro = aviso(
      montar([
        {
          id: 12,
          nome: 'Loja Sul',
          ultima_conversa_em: '2026-12-14T09:00:00Z',
        },
        { id: 15, nome: 'Loja Norte', ultima_conversa_em: null },
        {
          id: 18,
          nome: 'Loja Leste',
          ultima_conversa_em: '2026-12-02T09:00:00Z',
        },
      ])
    );
    expect(quadro.text()).toContain(
      'Este número também está em mais 3 WhatsApp do celular'
    );
    expect(quadro.text()).toContain(
      'Marcamos o que parece sem uso: toque nele para apagar.'
    );
    expect(rotulos(quadro)).toEqual([
      'Abrir Loja Norte',
      'Abrir Loja Leste',
      'Abrir Loja Sul',
    ]);
    expect(sinais(quadro)).toEqual([
      'Nenhuma conversa ainda',
      'Última conversa há 12 dias',
      'Última conversa hoje',
    ]);
    const linhas = quadro.findAll('[data-outro-canal]');
    expect(linhas[0].find('[data-sugerido-para-apagar]').exists()).toBe(true);
    expect(quadro.findAll('[data-sugerido-para-apagar]')).toHaveLength(1);
    expect(quadro.findAll('[data-o-que-se-perde]')).toHaveLength(1);
    const links = quadro.findAllComponents(RouterLinkStub);
    expect(links[0].props('to')).toEqual({
      ...MAIS_AJUSTES(15),
      query: { apagar: '1' },
    });
    // O canal em uso abre em Mais ajustes, sem o Apagar em destaque.
    expect(links[2].props('to')).toEqual(MAIS_AJUSTES(12));
    // Selo, sinal e o que se perde são lidos junto do link.
    const descritos = links[0]
      .attributes('aria-describedby')
      .split(' ')
      .map(id => quadro.find(`#${id}`).text());
    expect(descritos).toEqual([
      'Sugerido para apagar',
      'Nenhuma conversa ainda',
      'Nenhuma conversa some ao apagar.',
    ]);
  });

  it('o sugerido com conversas antigas avisa que elas somem do painel', () => {
    const quadro = aviso(
      montar([
        {
          id: 12,
          nome: 'Loja Sul',
          ultima_conversa_em: '2026-12-13T09:00:00Z',
        },
        {
          id: 15,
          nome: 'Loja Norte',
          ultima_conversa_em: '2026-05-01T09:00:00Z',
        },
      ])
    );
    expect(quadro.find('[data-o-que-se-perde]').text()).toBe(
      'Se apagar, as conversas dele somem do painel. Os contatos continuam.'
    );
    expect(sinais(quadro)[1]).toBe('Última conversa ontem');
  });

  it('nenhum com conversa: diz que qualquer um pode sair e não sugere', () => {
    const quadro = aviso(
      montar([
        { id: 12, nome: 'Loja Sul', ultima_conversa_em: null },
        { id: 15, nome: 'Loja Norte', ultima_conversa_em: null },
      ])
    );
    expect(quadro.text()).toContain(
      'Nenhum deles tem conversa: pode apagar qualquer um sem perder conversa.'
    );
    expect(quadro.find('[data-sugerido-para-apagar]').exists()).toBe(false);
    const links = quadro.findAllComponents(RouterLinkStub);
    expect(links.every(link => link.props('to').query?.apagar === '1')).toBe(
      true
    );
  });

  it('o nome quebra só depois de cada "_", nunca no meio da palavra', () => {
    const quadro = aviso(
      montar([{ id: 12, nome: 'WhatsApp_Loja_Sul', ultima_conversa_em: null }])
    );
    const partes = quadro
      .find('[data-outro-canal]')
      .findAll('.inline-block')
      .map(parte => parte.text());
    expect(partes).toEqual(['WhatsApp_', 'Loja_', 'Sul']);
  });

  it('empate no topo com um canal em uso: só os empatados abrem no Apagar em destaque', () => {
    const quadro = aviso(
      montar([
        {
          id: 12,
          nome: 'Loja Sul',
          ultima_conversa_em: '2026-12-14T09:00:00Z',
        },
        { id: 15, nome: 'Loja Norte', ultima_conversa_em: null },
        { id: 18, nome: 'Loja Leste', ultima_conversa_em: null },
      ])
    );
    expect(quadro.find('[data-sugerido-para-apagar]').exists()).toBe(false);
    const destinos = quadro
      .findAllComponents(RouterLinkStub)
      .map(link => link.props('to').query?.apagar || null);
    expect(destinos).toEqual(['1', '1', null]);
  });

  it('dois canais usados no mesmo dia empatam: nenhum é sugerido', () => {
    const quadro = aviso(
      montar([
        {
          id: 12,
          nome: 'Loja Sul',
          ultima_conversa_em: '2026-12-14T11:59:00Z',
        },
        {
          id: 15,
          nome: 'Loja Norte',
          ultima_conversa_em: '2026-12-14T11:58:00Z',
        },
      ])
    );
    expect(sinais(quadro)).toEqual([
      'Última conversa hoje',
      'Última conversa hoje',
    ]);
    expect(quadro.find('[data-sugerido-para-apagar]').exists()).toBe(false);
    // Os dois estão em uso: abrem em Mais ajustes sem o Apagar em destaque.
    expect(
      quadro
        .findAllComponents(RouterLinkStub)
        .every(link => link.props('to').query === undefined)
    ).toBe(true);
  });

  it('conta dias de calendário no fuso da conta: a conversa de ontem à noite é ontem', () => {
    const quadro = aviso(
      montar([
        {
          id: 12,
          nome: 'Loja Sul',
          ultima_conversa_em: '2026-12-13T23:00:00Z',
        },
      ])
    );
    expect(sinais(quadro)).toEqual(['Última conversa ontem']);
  });

  it('quem só vê: o e-mail pronto com a sugestão e os canais só para abrir', () => {
    const quadro = aviso(
      montar(
        [
          {
            id: 12,
            nome: 'Loja Sul',
            ultima_conversa_em: '2026-12-10T09:00:00Z',
          },
          { id: 15, nome: 'Loja Norte', ultima_conversa_em: null },
        ],
        {
          provide: {
            canalSoPodeVer: true,
            canalPedidoAoAdmin: {
              nome: 'Bruno',
              email: 'bruno#suporte@exemplo.com',
              endereco: 'mailto:bruno@exemplo.com',
            },
          },
        }
      )
    );
    expect(quadro.text()).toContain(
      'Marcamos o que parece sem uso: peça para apagar esse.'
    );
    // Quem só vê não apaga: o selo não traz a lixeira e a frase fala de quando for apagado.
    expect(quadro.find('[data-sugerido-para-apagar]').text()).toBe(
      'Parece sem uso'
    );
    expect(quadro.find('[data-o-que-se-perde]').text()).toBe(
      'Se for apagado, nenhuma conversa some.'
    );
    const pedir = quadro.find('[data-pedir-para-apagar]');
    expect(pedir.text()).toBe('Pedir a Bruno para apagar');
    // O # do e-mail vai codificado: senão viraria o fim do endereço e o pedido sairia sem assunto nem texto.
    expect(
      pedir
        .attributes('href')
        .startsWith('mailto:bruno%23suporte@exemplo.com?subject=')
    ).toBe(true);
    const endereco = decodeURIComponent(pedir.attributes('href'));
    expect(endereco).toContain('“WhatsApp oficial Loja”');
    expect(endereco).toContain(
      'O que parece sem uso é “Loja Norte” (nenhuma conversa ainda)'
    );
    expect(sinais(quadro)).toEqual([
      'Nenhuma conversa ainda',
      'Última conversa há 4 dias',
    ]);
    const links = quadro.findAllComponents(RouterLinkStub);
    expect(links[0].props('to')).toEqual({
      name: 'settings_inbox_show',
      params: { accountId: '7', inboxId: 15 },
    });
  });

  it('quem só vê, sem sugestão: o pedido de sempre', () => {
    const quadro = aviso(
      montar([{ id: 12, nome: 'Loja Sul' }], {
        provide: {
          canalSoPodeVer: true,
          canalPedidoAoAdmin: { nome: 'Bruno', email: 'bruno@exemplo.com' },
        },
      })
    );
    const endereco = decodeURIComponent(
      quadro.find('[data-pedir-para-apagar]').attributes('href')
    );
    expect(endereco).toContain('“Loja Sul”');
    expect(endereco).not.toContain('parece sem uso');
  });

  it('quem só vê, sem administrador com e-mail: o pedido de ajuda à equipe', () => {
    const quadro = aviso(
      montar([{ id: 12, nome: 'Loja Sul' }], {
        provide: { canalSoPodeVer: true },
      })
    );
    expect(quadro.find('[data-pedir-para-apagar]').exists()).toBe(false);
    expect(quadro.find('[data-pedir-ajuda]').text()).toBe(
      'CANAL_24H.AJUDA.MESMO_NUMERO_SO_VER'
    );
  });

  it('sem outro canal que a pessoa abra: nenhum aviso', () => {
    expect(aviso(montar([])).exists()).toBe(false);
  });

  it('a linha da frente não repete o aviso', () => {
    expect(
      aviso(montar([{ id: 12, nome: 'Loja Sul' }], { onde: 'frente' })).exists()
    ).toBe(false);
  });
});
