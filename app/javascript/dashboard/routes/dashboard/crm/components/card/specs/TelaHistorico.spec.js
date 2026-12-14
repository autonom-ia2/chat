import { mount } from '@vue/test-utils';
import TelaHistorico from '../telas/TelaHistorico.vue';

// #1975 — no pedido de pessoa, o histórico do card leva direto à conversa.
const item = (tipo, conversaId) => ({
  id: `${tipo}-${conversaId}`,
  tipo,
  conversaId,
  title: tipo,
  detail: 'Motivo: cliente quer trocar o produto',
});
const montar = (itens, conversa = {}) =>
  mount(TelaHistorico, {
    props: {
      dias: [{ dia: 'hoje', rotulo: 'Hoje', itens }],
      conversas: [{ id: 41, display_id: 7, status: 'open', ...conversa }],
    },
  });
const estados = wrapper =>
  wrapper.findAll('[data-estado-pedido]').map(estado => estado.text());

describe('TelaHistorico: atalho "Abrir conversa" (#1975)', () => {
  it('o pedido de pessoa abre a conversa dele pelo número', async () => {
    const wrapper = montar([item('ai_handoff_requested', 41)]);
    const botao = wrapper.find('[data-abrir-conversa]');
    expect(botao.exists()).toBe(true);
    expect(botao.attributes('type')).toBe('button');
    await botao.trigger('click');
    expect(wrapper.emitted('conversa')).toEqual([[7]]);
  });

  it('sem a conversa no card, ou fora do pedido de pessoa, não há atalho', () => {
    const wrapper = montar([
      item('ai_handoff_requested', 99),
      item('ai_handoff_withdrawn', 41),
      item('card_moved', 41),
    ]);
    expect(wrapper.find('[data-abrir-conversa]').exists()).toBe(false);
  });

  it('o pedido diz em que pé está: esperando, já assumido ou resolvido', () => {
    const esperando = montar([item('ai_handoff_requested', 41)]);
    expect(esperando.find('[data-estado-pedido]').text()).toBe(
      'CRM_CARD.HISTORICO.ESPERANDO'
    );
    // A lista vem da mais nova para a mais velha.
    const assumido = montar([
      item('ai_handoff_pickup', 41),
      item('ai_handoff_requested', 41),
    ]);
    expect(assumido.find('[data-estado-pedido]').text()).toBe(
      'CRM_CARD.HISTORICO.JA_ASSUMIDA'
    );
    expect(assumido.find('[data-abrir-conversa]').exists()).toBe(false);
    const resolvido = montar([
      item('ai_handoff_withdrawn', 41),
      item('ai_handoff_invite', 41),
    ]);
    expect(resolvido.find('[data-estado-pedido]').text()).toBe(
      'CRM_CARD.HISTORICO.JA_RESOLVIDO'
    );
  });

  it('passou direto para uma pessoa: o pedido não fica esperando', () => {
    const wrapper = montar([
      item('ai_handoff', 41),
      item('ai_handoff_requested', 41),
    ]);
    expect(estados(wrapper)).toEqual(['CRM_CARD.HISTORICO.JA_ASSUMIDA']);
    expect(wrapper.find('[data-abrir-conversa]').exists()).toBe(false);
  });

  it('a conversa como está agora manda: alguém atendendo ou encerrada não mostra espera', () => {
    const atendida = montar([item('ai_handoff_requested', 41)], {
      assignee_id: 3,
    });
    expect(estados(atendida)).toEqual(['CRM_CARD.HISTORICO.JA_ASSUMIDA']);
    expect(atendida.find('[data-abrir-conversa]').exists()).toBe(false);
    const encerrada = montar([item('ai_handoff_invite', 41)], {
      status: 'resolved',
    });
    expect(estados(encerrada)).toEqual(['CRM_CARD.HISTORICO.ENCERRADA']);
  });

  it('um convite mais novo substitui o pedido: um aviso e um botão só', () => {
    const wrapper = montar([
      item('ai_handoff_invite', 41),
      item('ai_handoff_requested', 41),
    ]);
    expect(estados(wrapper)).toEqual(['CRM_CARD.HISTORICO.ESPERANDO']);
    expect(wrapper.findAll('[data-abrir-conversa]')).toHaveLength(1);
  });

  it('o motivo longo fica em 3 linhas e abre por "Ver tudo", no toque e no teclado', async () => {
    const longo = item('ai_handoff_invite', 41);
    longo.detail = `Por quê: ${'cliente quer trocar o produto '.repeat(8)}`;
    const wrapper = montar([longo]);
    expect(wrapper.find('.line-clamp-3').exists()).toBe(true);
    const ver = wrapper.find('[data-ver-motivo]');
    expect(ver.attributes('aria-expanded')).toBe('false');
    await ver.trigger('click');
    expect(wrapper.find('.line-clamp-3').exists()).toBe(false);
    expect(ver.attributes('aria-expanded')).toBe('true');
  });

  it('motivo curto não ganha "Ver tudo"', () => {
    const wrapper = montar([item('ai_handoff_requested', 41)]);
    expect(wrapper.find('[data-ver-motivo]').exists()).toBe(false);
  });
});
