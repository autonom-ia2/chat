import { mount } from '@vue/test-utils';
import MaterialLinha from '../../components/pagina/MaterialLinha.vue';

// #3532 — a linha de um material que não deu para ler diz o porquê e o passo, com os botões que existem ali.
const M = 'AGENTS.JORNADA.PAGINA.SABE.MOTIVO';
const site = (motivo, extra = {}) => ({
  id: 4,
  source_type: 'link',
  reference: 'https://rodrigovictor.ai',
  status: 'failed',
  motivo,
  ...extra,
});
const montar = (fonte, props = {}) =>
  mount(MaterialLinha, {
    props: { fonte, nomeAgente: 'Bia', podeGerenciar: true, ...props },
  });

describe('MaterialLinha com o motivo do servidor', () => {
  it('a site that blocks reading: the reason, the step and the conversation first', async () => {
    const wrapper = montar(site('site_fechado'), { podeContar: true });
    expect(wrapper.get('[data-estado-texto]').text()).toBe(
      `${M}.SITE_FECHADO.TITULO`
    );
    expect(wrapper.get('[data-problema]').text()).toBe(
      `${M}.SITE_FECHADO.TEXTO`
    );
    const acoes = wrapper.findAll('[data-acao]');
    expect(acoes.map(acao => acao.attributes('data-acao'))).toEqual([
      'contar',
      'arquivo',
    ]);
    await acoes[0].trigger('click');
    await acoes[1].trigger('click');
    expect(wrapper.emitted('contar')).toHaveLength(1);
    expect(wrapper.emitted('mandarOutro')).toHaveLength(1);
    expect(wrapper.find('[data-mandar-outro]').exists()).toBe(false);
  });

  it('without the conversation, no button leads to it and the text says to send a file', () => {
    const wrapper = montar(site('site_fechado'));
    expect(wrapper.get('[data-problema]').text()).toBe(
      `${M}.SITE_FECHADO.TEXTO_SEM_CONVERSA`
    );
    expect(
      wrapper.findAll('[data-acao]').map(acao => acao.attributes('data-acao'))
    ).toEqual(['arquivo']);
  });

  it('a page that does not exist shows the whole address and fixes it in place', async () => {
    const wrapper = montar(site('site_nao_existe'), {
      podeCorrigirEndereco: true,
    });
    expect(wrapper.find('.line-clamp-2').exists()).toBe(true);
    await wrapper.get('[data-acao="endereco"]').trigger('click');
    expect(wrapper.emitted('corrigirEndereco')[0]).toEqual([
      expect.objectContaining({ id: 4 }),
    ]);
  });

  it('while the reading by itself is ahead, says when and asks nothing', () => {
    const wrapper = montar(
      site('site_fora_do_ar', { nova_leitura_em: '2999-01-01T12:00:00Z' }),
      { podeContar: true }
    );
    expect(wrapper.get('[data-problema]').text()).toBe(
      `${M}.SITE_FORA_DO_AR.AGENDADO`
    );
    expect(wrapper.find('.i-lucide-clock').exists()).toBe(true);
    const [contar] = wrapper.findAll('[data-acao]');
    expect(contar.attributes('data-acao')).toBe('contar');
  });

  it('our own problem offers reading again where that exists', async () => {
    const wrapper = montar(
      { ...site('erro_nosso'), source_type: 'pdf', reference: 'regras.pdf' },
      { podeContar: true }
    );
    await wrapper.get('[data-acao="ler"]').trigger('click');
    expect(wrapper.emitted('lerDeNovo')).toHaveLength(1);
  });

  it('a weak material that went in is Ready, with what it lacks', async () => {
    const wrapper = montar(
      site('aceito_com_aviso', {
        status: 'ready',
        review: { status: 'accepted', label: 'fraca', faltou: ['precos'] },
      }),
      { podeContar: true }
    );
    expect(wrapper.get('[data-estado-texto]').text()).toContain(
      'AGENTS.JORNADA.PAGINA.SABE.PRONTO'
    );
    expect(wrapper.get('[data-aviso]').text()).toContain(`${M}.AVISO`);
    await wrapper.get('[data-aviso] [data-acao="contar"]').trigger('click');
    expect(wrapper.emitted('contar')).toHaveLength(1);
  });

  it('a weak official material of a hired agent says who takes care of it, with no button (#3579)', () => {
    const wrapper = montar(
      site('aceito_com_aviso', {
        status: 'ready',
        review: { status: 'accepted', label: 'fraca', faltou: ['precos'] },
      }),
      { mantido: true, podeGerenciar: true }
    );
    expect(wrapper.get('[data-aviso]').text()).toContain(`${M}.AVISO_MANTIDO`);
    expect(wrapper.find('[data-aviso] [data-acao]').exists()).toBe(false);
  });

  it('says it is trying again while the server reads by itself', () => {
    const wrapper = montar(
      site(null, {
        status: 'processing',
        metadata: { progresso: { tentativa: 2 } },
      })
    );
    expect(wrapper.get('[data-estado-texto]').text()).toBe(`${M}.TENTANDO`);
  });

  it('keeps the old text and button when there is no reason', () => {
    const wrapper = montar(site(null));
    expect(wrapper.find('[data-mandar-outro]').exists()).toBe(true);
    expect(wrapper.find('[data-acao]').exists()).toBe(false);
  });

  it('the warning of a Ready material adds a file and never replaces the good one', async () => {
    const wrapper = montar(
      site('aceito_com_aviso', {
        status: 'ready',
        review: { status: 'accepted', label: 'fraca', faltou: ['precos'] },
      })
    );
    await wrapper.get('[data-aviso] [data-acao="arquivo"]').trigger('click');
    expect(wrapper.emitted('mandarNovo')).toHaveLength(1);
    expect(wrapper.emitted('mandarOutro')).toBeUndefined();
  });

  describe('sem crédito na OpenAI (#3202)', () => {
    const semCredito = { ...site('ia_sem_credito'), source_type: 'pdf' };
    const comPermissoes = permissions => ({
      global: {
        mocks: {
          $store: {
            getters: {
              getCurrentUser: { accounts: [{ id: 1, permissions }] },
              getCurrentAccountId: 1,
            },
          },
        },
      },
    });

    it('shows "Colocar crédito na OpenAI" to whoever looks after the key', () => {
      const wrapper = mount(MaterialLinha, {
        props: { fonte: semCredito, nomeAgente: 'Bia', podeGerenciar: true },
        ...comPermissoes(['administrator']),
      });
      expect(
        wrapper.findAll('[data-acao]').map(a => a.attributes('data-acao'))
      ).toEqual(['credito', 'ler']);
      expect(wrapper.get('[data-acao="credito"]').text()).toBe(
        'AGENTS.JORNADA.CRIAR.CONTE.SEM_CREDITO_LINK'
      );
    });

    it('for everyone else: tell the administrator, no button to a page that refuses', () => {
      const wrapper = mount(MaterialLinha, {
        props: { fonte: semCredito, nomeAgente: 'Bia', podeGerenciar: true },
        ...comPermissoes(['autonomia_manage']),
      });
      expect(wrapper.find('[data-acao="credito"]').exists()).toBe(false);
      expect(wrapper.get('[data-problema]').text()).toBe(
        `${M}.IA_SEM_CREDITO.TEXTO_AVISAR`
      );
    });
  });
});
