import { flushPromises, mount } from '@vue/test-utils';
import OndeQuandoEscolha from '../components/OndeQuandoEscolha.vue';
import { trocaNoCanal } from '../utils/canais';

const permissoes = vi.hoisted(() => ({ quemRecebe: true, conectar: true }));
vi.mock('../composables/usePermissoesDaJornada', async () => {
  const { computed } = await import('vue');
  return {
    usePermissoesDaJornada: () => ({
      podeConectarCanal: computed(() => permissoes.conectar),
      podeEscolherQuemRecebe: computed(() => permissoes.quemRecebe),
      crmLigado: computed(() => true),
    }),
  };
});
vi.mock('vue-router', () => ({
  useRouter: () => ({ resolve: rota => ({ href: `/app/${rota.name}` }) }),
}));

const canais = [
  { inbox_id: 10, name: 'WhatsApp da Loja', occupied_by: null },
  {
    inbox_id: 11,
    name: 'WhatsApp do Centro',
    occupied_by: {
      kind: 'agent',
      agent_id: 9,
      agent_name: 'Bia',
      operating: true,
    },
  },
  { inbox_id: 12, name: 'Instagram', occupied_by: { kind: 'external' } },
  {
    inbox_id: 13,
    name: 'Site',
    occupied_by: { kind: 'agent', agent_id: 5, agent_name: 'Duda' },
  },
];

const montar = props =>
  mount(OndeQuandoEscolha, {
    props: {
      canais,
      agenteId: 5,
      nome: 'Duda',
      onde: 10,
      quando: 'always',
      ...props,
    },
    attachTo: document.body,
  });

const grupo = (wrapper, rotulo) =>
  wrapper
    .findAll('[role="radiogroup"]')
    .find(g => g.attributes('aria-label') === rotulo);
const opcoes = (wrapper, rotulo) =>
  grupo(wrapper, rotulo).findAll('[role="radio"]');
const ONDE = 'AGENTS.JORNADA.ONDE_QUANDO.ONDE';
const QUANDO = 'AGENTS.JORNADA.ONDE_QUANDO.QUANDO';

describe('OndeQuandoEscolha', () => {
  beforeEach(() => {
    permissoes.quemRecebe = true;
    permissoes.conectar = true;
  });

  it('says the channel type next to each inbox name (#1369), WhatsApp first and the rest a tap away (#3785)', async () => {
    const wrapper = montar({
      canais: [
        {
          inbox_id: 21,
          name: 'Clara',
          channel_type: 'Channel::WebWidget',
          occupied_by: null,
        },
        {
          inbox_id: 22,
          name: 'Integração',
          channel_type: 'Channel::Api',
          occupied_by: { kind: 'external' },
        },
        {
          inbox_id: 20,
          name: 'HUBBER COMUNIDADE',
          channel_type: 'Channel::Api',
          canal: 'whatsapp',
          occupied_by: null,
        },
        {
          inbox_id: 23,
          name: 'Twilio',
          channel_type: 'Channel::TwilioSms',
          occupied_by: null,
        },
      ],
      onde: null,
    });
    // Só o WhatsApp livre à vista (a Channel::Api da WAHA é WhatsApp); os outros três, a um toque.
    let onde = opcoes(wrapper, ONDE);
    expect(onde).toHaveLength(1);
    expect(onde[0].text()).toContain('HUBBER COMUNIDADE');
    expect(onde[0].get('[data-etiqueta]').text()).toBe(
      'AGENTS.JORNADA.ONDE_QUANDO.TIPO.WHATSAPP'
    );
    const verTodos = wrapper.get('[data-ver-todos]');
    expect(verTodos.text()).toBe('AGENTS.JORNADA.ONDE_QUANDO.VER_TODOS');
    expect(verTodos.classes()).toContain('min-h-11');

    await verTodos.trigger('click');
    onde = opcoes(wrapper, ONDE);
    const [whatsapp, site, twilio, api] = onde;
    expect(whatsapp.text()).toContain('HUBBER COMUNIDADE');
    expect(site.get('[data-etiqueta]').text()).toBe(
      'AGENTS.JORNADA.ONDE_QUANDO.TIPO.SITE'
    );
    expect(twilio.find('[data-etiqueta]').exists()).toBe(false);
    // "API" não diz nada a quem atende: sem etiqueta; e a caixa que não dá para escolher vem por último.
    expect(api.attributes('aria-disabled')).toBe('true');
    expect(api.find('[data-etiqueta]').exists()).toBe(false);
    expect(wrapper.find('[data-ver-todos]').exists()).toBe(false);
    // O foco vai para a primeira caixa que apareceu.
    expect(document.activeElement).toBe(site.element);
    wrapper.unmount();
  });

  it('keeps the chosen inbox in view even when it is not a WhatsApp', () => {
    const wrapper = montar({
      canais: [
        {
          inbox_id: 30,
          name: 'Zap',
          channel_type: 'Channel::Whatsapp',
          occupied_by: null,
        },
        {
          inbox_id: 31,
          name: 'Site',
          channel_type: 'Channel::WebWidget',
          occupied_by: null,
        },
        {
          inbox_id: 32,
          name: 'E-mail',
          channel_type: 'Channel::Email',
          occupied_by: null,
        },
      ],
      onde: 31,
    });
    const onde = opcoes(wrapper, ONDE);
    expect(onde.map(o => o.text())).toEqual([
      expect.stringContaining('Zap'),
      expect.stringContaining('Site'),
    ]);
    expect(onde[1].attributes('aria-checked')).toBe('true');
    wrapper.unmount();
  });

  it('focuses the first inbox that appeared, even with the chosen one in the middle', async () => {
    const wrapper = montar({
      canais: [
        {
          inbox_id: 30,
          name: 'Zap',
          channel_type: 'Channel::Whatsapp',
          occupied_by: null,
        },
        {
          inbox_id: 31,
          name: 'Site',
          channel_type: 'Channel::WebWidget',
          occupied_by: null,
        },
        {
          inbox_id: 32,
          name: 'E-mail',
          channel_type: 'Channel::Email',
          occupied_by: null,
        },
      ],
      onde: 32,
    });
    await wrapper.get('[data-ver-todos]').trigger('click');
    const onde = opcoes(wrapper, ONDE);
    expect(onde.map(o => o.text())).toEqual([
      expect.stringContaining('Zap'),
      expect.stringContaining('Site'),
      expect.stringContaining('E-mail'),
    ]);
    expect(document.activeElement).toBe(onde[1].element);
    wrapper.unmount();
  });

  it('shows the whole list when there is no free WhatsApp', () => {
    const wrapper = montar();
    expect(opcoes(wrapper, ONDE)).toHaveLength(4);
    expect(wrapper.find('[data-ver-todos]').exists()).toBe(false);
    wrapper.unmount();
  });

  it('gives the inbox with another system a way out: its settings, or whom to ask (#3785)', () => {
    const wrapper = montar();
    const externa = opcoes(wrapper, ONDE)[3];
    expect(externa.text()).toContain(
      'AGENTS.JORNADA.ONDE_QUANDO.EXTERNO_TEXTO'
    );
    const saida = wrapper.get('[data-saida-externa]');
    expect(saida.attributes('href')).toBe('/app/settings_inbox_show');
    expect(saida.attributes('target')).toBe('_blank');
    expect(saida.text()).toContain('AGENTS.JORNADA.ONDE_QUANDO.EXTERNO_ABRIR');
    wrapper.unmount();

    permissoes.conectar = false;
    const semPermissao = montar();
    expect(opcoes(semPermissao, ONDE)[3].text()).toContain(
      'AGENTS.JORNADA.ONDE_QUANDO.EXTERNO_PEDIR'
    );
    expect(semPermissao.find('[data-saida-externa]').exists()).toBe(false);
    semPermissao.unmount();
  });

  it('never renders a native select', () => {
    const wrapper = montar();
    expect(wrapper.find('select').exists()).toBe(false);
    wrapper.unmount();
  });

  it('lists free, own, busy and external inboxes as 44 px radio cards', () => {
    const wrapper = montar();
    const onde = opcoes(wrapper, ONDE);

    expect(onde).toHaveLength(4);
    expect(onde.every(o => o.classes().includes('min-h-11'))).toBe(true);
    expect(onde[0].attributes('aria-checked')).toBe('true');
    expect(onde[0].text()).toContain('WhatsApp da Loja');
    // O canal que já é deste agente aparece como livre, junto das livres (#3785: livres antes das ocupadas).
    expect(onde[1].text()).toContain('Site');
    expect(onde[1].text()).not.toContain('OCUPADO');
    expect(onde[2].text()).toContain('AGENTS.JORNADA.ONDE_QUANDO.OCUPADO');
    expect(onde[2].text()).toContain(
      'AGENTS.JORNADA.ONDE_QUANDO.OCUPADO_TEXTO'
    );
    expect(onde[3].attributes('aria-disabled')).toBe('true');
    expect(onde[3].text()).toContain(
      'AGENTS.JORNADA.ONDE_QUANDO.EXTERNO_TEXTO'
    );
    wrapper.unmount();
  });

  // Regra G (#1788): caixa de que a pessoa não é membro aparece desabilitada, com o motivo.
  it('shows an inbox out of reach as disabled, with the reason', async () => {
    const wrapper = montar({
      canais: [
        ...canais,
        { inbox_id: 14, name: 'Suporte', occupied_by: null, alcanca: false },
      ],
    });
    const fora = opcoes(wrapper, ONDE)[4];

    expect(fora.attributes('aria-disabled')).toBe('true');
    expect(fora.text()).toContain(
      'AGENTS.JORNADA.ONDE_QUANDO.FORA_DO_ALCANCE_TEXTO'
    );
    await fora.trigger('click');
    expect(wrapper.emitted('update:onde')).toBeUndefined();
    wrapper.unmount();
  });

  it('does not let the external inbox be chosen', async () => {
    const wrapper = montar();
    await opcoes(wrapper, ONDE)[3].trigger('click');
    expect(wrapper.emitted('update:onde')).toBeUndefined();
    wrapper.unmount();
  });

  it('warns about the swap when a busy inbox is chosen', async () => {
    const wrapper = montar({ onde: 11 });
    expect(wrapper.get('[data-troca]').text()).toBe(
      'AGENTS.JORNADA.ONDE_QUANDO.TROCA'
    );
    wrapper.unmount();

    const livre = montar({ onde: 10 });
    expect(livre.find('[data-troca]').exists()).toBe(false);
    livre.unmount();
  });

  it('moves with the arrow keys, skipping the disabled option', async () => {
    const wrapper = montar({ onde: 11 });
    const onde = opcoes(wrapper, ONDE);
    expect(onde[2].attributes('tabindex')).toBe('0');
    expect(onde[0].attributes('tabindex')).toBe('-1');

    // Depois da ocupada vem a do outro sistema (desabilitada): a seta pula e volta ao começo.
    await onde[2].trigger('keydown', { key: 'ArrowDown' });
    expect(wrapper.emitted('update:onde')).toEqual([[10]]);
    wrapper.unmount();
  });

  it('sums up "when" in one line, and "Mudar" opens the options with the focus on the chosen one', async () => {
    const wrapper = montar({
      horarios: { 10: 'seg a sex, 9h às 18h', 11: null },
    });
    expect(wrapper.find('[data-quando] [role="radiogroup"]').exists()).toBe(
      false
    );
    const resumo = wrapper.get('[data-quando-resumo]');
    expect(resumo.text()).toContain('AGENTS.JORNADA.ONDE_QUANDO.SEMPRE');
    expect(resumo.text()).toContain('AGENTS.JORNADA.ONDE_QUANDO.SEMPRE_TEXTO');

    await wrapper.get('[data-mudar-quando]').trigger('click');
    await flushPromises();
    let quando = opcoes(wrapper, QUANDO);
    expect(quando.map(o => o.attributes('aria-disabled'))).toEqual([
      undefined,
      undefined,
      undefined,
    ]);
    expect(quando[1].text()).toContain(
      'AGENTS.JORNADA.ONDE_QUANDO.DENTRO_TEXTO'
    );
    expect(document.activeElement).toBe(quando[0].element);

    await wrapper.setProps({ onde: 11 });
    quando = opcoes(wrapper, QUANDO);
    expect(quando[1].attributes('aria-disabled')).toBe('true');
    expect(quando[2].attributes('aria-disabled')).toBe('true');
    expect(wrapper.text()).toContain('AGENTS.JORNADA.ONDE_QUANDO.SEM_HORARIO');
    wrapper.unmount();
  });

  it('with no hours in the inbox, the summary has nothing to change and says what is missing', () => {
    const wrapper = montar({ onde: 11, horarios: { 11: null } });
    expect(wrapper.find('[data-mudar-quando]').exists()).toBe(false);
    expect(wrapper.get('[data-quando-resumo]').text()).toContain(
      'AGENTS.JORNADA.ONDE_QUANDO.SEMPRE'
    );
    expect(wrapper.text()).toContain('AGENTS.JORNADA.ONDE_QUANDO.SEM_HORARIO');
    wrapper.unmount();
  });

  it('with no hours but saved in "only during hours", "Mudar" stays to go back to "always"', async () => {
    const wrapper = montar({
      onde: 11,
      quando: 'business_hours',
      horarios: { 11: null },
    });
    expect(wrapper.get('[data-quando-resumo]').text()).toContain(
      'AGENTS.JORNADA.ONDE_QUANDO.DENTRO'
    );
    await wrapper.get('[data-mudar-quando]').trigger('click');
    const quando = opcoes(wrapper, QUANDO);
    await quando[0].trigger('click');
    expect(wrapper.emitted('update:quando')).toEqual([['always']]);
    wrapper.unmount();
  });

  it('keeps the option without hours text when the inbox is unknown', async () => {
    const wrapper = montar({ horarios: {} });
    await wrapper.get('[data-mudar-quando]').trigger('click');
    const quando = opcoes(wrapper, QUANDO);
    expect(quando[1].attributes('aria-disabled')).toBeUndefined();
    expect(quando[1].text()).not.toContain('DENTRO_TEXTO');
    wrapper.unmount();
  });

  it('goes back to "always" when the chosen inbox has no hours', async () => {
    const wrapper = montar({
      quando: 'business_hours',
      horarios: { 11: null },
    });
    await opcoes(wrapper, ONDE)[2].trigger('click');
    expect(wrapper.emitted('update:onde')).toEqual([[11]]);
    expect(wrapper.emitted('update:quando')).toEqual([['always']]);
    wrapper.unmount();
  });

  it('says busy inboxes are hidden when the occupation could not be read', () => {
    const wrapper = montar({ semLeitura: true, canais: [canais[0]] });
    expect(wrapper.text()).toContain('AGENTS.JORNADA.ONDE_QUANDO.SEM_LEITURA');
    wrapper.unmount();
  });

  it('says every inbox is taken when none is free', () => {
    const wrapper = montar({ canais: [canais[1], canais[2]], onde: null });
    expect(wrapper.text()).toContain(
      'AGENTS.JORNADA.ONDE_QUANDO.TODOS_OCUPADOS'
    );
    wrapper.unmount();
  });

  it('links to Assignment only for whoever can open it', () => {
    const wrapper = montar();
    const link = wrapper.get('[data-quem-recebe]');
    expect(link.attributes('href')).toBe('/app/crm_handoff_settings_index');
    expect(link.attributes('target')).toBe('_blank');
    wrapper.unmount();

    permissoes.quemRecebe = false;
    const semPermissao = montar();
    expect(semPermissao.find('[data-quem-recebe]').exists()).toBe(false);
    expect(semPermissao.text()).toContain(
      'AGENTS.JORNADA.ONDE_QUANDO.QUEM_RECEBE_SEM_PERMISSAO'
    );
    semPermissao.unmount();
  });
});

describe('troca de canal ocupado (#1366)', () => {
  const comCaixas = caixas =>
    canais.map(canal =>
      canal.inbox_id === 11
        ? { ...canal, occupied_by: { ...canal.occupied_by, caixas } }
        : canal
    );

  it('warns that the other agent stops answering when it was its last inbox', () => {
    const wrapper = montar({ canais: comCaixas(1), onde: 11 });
    expect(wrapper.get('[data-troca-para]').text()).toBe(
      'AGENTS.JORNADA.ONDE_QUANDO.TROCA_PARA'
    );
    wrapper.unmount();
  });

  it('does not warn when the other agent still has another inbox', () => {
    const wrapper = montar({ canais: comCaixas(2), onde: 11 });
    expect(wrapper.find('[data-troca]').exists()).toBe(true);
    expect(wrapper.find('[data-troca-para]').exists()).toBe(false);
    wrapper.unmount();
  });
});

describe('trocaNoCanal', () => {
  it('describes the swap only for an inbox of another agent', () => {
    expect(trocaNoCanal(canais, 11, 5)).toEqual({
      agenteId: 9,
      nome: 'Bia',
      canal: 'WhatsApp do Centro',
      atendia: true,
      ultimaCaixa: false,
    });
    expect(trocaNoCanal(canais, 10, 5)).toBeNull();
    expect(trocaNoCanal(canais, 13, 5)).toBeNull();
    expect(trocaNoCanal(canais, 12, 5)).toBeNull();
  });
});
