import {
  lendoAgora,
  montarFila,
  nomeDoAgente,
  redeParada,
} from '../filaDoCuidado';
import { ANA, BIA, painelDoCuidado, rede } from './painelDoCuidado';

// #4059: quem espera a dona, numa fila só, na ordem em que ela resolve.
const item = (id, kind, extra = {}) => ({
  id,
  kind,
  network: 'instagram',
  author: `p_${id}`,
  text: 'Oi',
  ...extra,
});
const painel = (to_see, extra = {}) =>
  painelDoCuidado({
    care: 'on',
    modes: ['comment', 'private'],
    to_see,
    ...extra,
  });
const mandavel = { can_send_private: true, can_send_all: true };
const resumo = fila => fila.linhas.map(({ tipo, acao }) => [tipo, acao]);

describe('filaDoCuidado', () => {
  it.each([
    ['complaint', {}, 'RECLAMOU', 'responder'],
    ['material_pending', mandavel, 'NAO_RECEBEU', 'mandar'],
    ['queue_off', mandavel, 'NAO_RECEBEU', 'mandar'],
    [
      'failed',
      { can_send_private: true, can_retry: true },
      'NAO_RECEBEU',
      'mandar',
    ],
    ['failed', {}, 'NAO_DEIXOU', 'responder'],
    ['expired', {}, 'PRAZO', 'responder'],
    ['material_older', {}, 'PRAZO', 'responder'],
    ['material', {}, 'PRAZO', 'responder'],
    ['material', { can_turn_on_private: true }, 'LIGAR', 'ligar'],
    ['queue_off', { can_turn_on_private: true }, 'LIGAR_FILA', 'ligar'],
    ['material_paused', {}, 'NAO_RECEBEU', 'responder'],
    ['unsure', { conversation_path: '/c/1' }, 'NAO_SEI', 'abrir'],
    ['unsure', {}, 'NAO_SEI', 'responder'],
    ['no_private', {}, 'PERGUNTOU', 'responder'],
    ['kept', {}, 'PERGUNTOU', 'responder'],
    ['no_permission', {}, 'PERGUNTOU', 'responder'],
    ['close_person', {}, 'PROXIMO', 'responder'],
    ['not_caught', {}, 'SEM_RESPOSTA', 'responder'],
    ['unread', {}, 'SEM_RESPOSTA', 'responder'],
    ['paused', {}, 'SEM_RESPOSTA', 'responder'],
    ['um_motivo_novo', {}, 'SEM_RESPOSTA', 'responder'],
  ])('%s %o: %s, com "%s"', (kind, extra, tipo, acao) => {
    expect(resumo(montarFila(painel([item('1', kind, extra)])))).toEqual([
      [tipo, acao],
    ]);
  });

  it('a ordem: reclamação, quem não recebeu, perguntas, próximos, o resto e os de antes', () => {
    const fila = montarFila(
      painel([
        item('1', 'waiting'),
        item('2', 'unread'),
        item('3', 'close_person'),
        item('4', 'kept'),
        item('5', 'failed'),
        item('6', 'material_pending', mandavel),
        item('7', 'material_pending', mandavel),
        item('8', 'complaint'),
      ])
    );
    expect(fila.linhas.map(({ tipo }) => tipo)).toEqual([
      'RECLAMOU',
      'MANDAR_TODOS',
      'NAO_DEIXOU',
      'PERGUNTOU',
      'PROXIMO',
      'SEM_RESPOSTA',
      'ANTES',
    ]);
  });

  it('quem o envio para todos não alcança tem a linha própria; alguém próximo diz por quê', () => {
    const proxima = item('3', 'material_pending', {
      can_send_private: true,
      close_person: true,
    });
    const fila = montarFila(
      painel([
        item('1', 'material_pending', mandavel),
        item('2', 'material_pending', mandavel),
        proxima,
      ])
    );
    expect(fila.linhas[0].itens.map(({ id }) => id)).toEqual(['1', '2']);
    expect(fila.linhas[1]).toMatchObject({ id: '3', dica: 'PROXIMO' });
    expect(montarFila(painel([proxima])).linhas[0].dica).toBeNull();
  });

  it('quem já está recebendo sai da fila', () => {
    const fila = montarFila(painel([item('1', 'material_pending', mandavel)]), {
      indo: ['1'],
    });
    expect(fila.linhas).toEqual([]);
  });

  it('os de antes: um grupo quando o agente pode ler; senão, um por um', () => {
    const dois = painel([item('1', 'waiting'), item('2', 'waiting')]);
    expect(resumo(montarFila(dois))).toEqual([
      ['ANTES', 'deixar-com-o-agente'],
    ]);
    expect(montarFila(dois, { agenteLe: false }).linhas).toHaveLength(2);
  });

  it('o agente lendo: ninguém é cobrado da dona; passados 10 minutos, quem sobrou volta', () => {
    const ha = minutos =>
      painel([item('1', 'waiting')], {
        read_old: true,
        read_old_at: new Date(Date.now() - minutos * 60000).toISOString(),
      });
    expect(lendoAgora(ha(2))).toBe(1);
    expect(montarFila(ha(2)).linhas).toEqual([]);
    expect(lendoAgora(ha(11))).toBe(0);
    expect(resumo(montarFila(ha(11)))).toEqual([['SEM_RESPOSTA', 'responder']]);
  });

  it('o que passou de 7 dias e o que não pedia resposta ficam fora da fila', () => {
    const lista = [
      item('1', 'older', { waiting: false }),
      item('2', 'older', { read: true, waiting: false }),
      item('3', 'skipped', { waiting: false }),
    ];
    const fila = montarFila(painel(lista));
    expect(fila.linhas).toEqual([]);
    expect(fila.antigos.map(({ id }) => id)).toEqual(['1']);
    expect(fila.naoPediam.map(({ id }) => id)).toEqual(['2', '3']);
    // Só no privado, ninguém respondeu o comentário: ele é da dona.
    const soPrivado = montarFila(
      painel([item('3', 'skipped', { waiting: true })], { modes: ['private'] })
    );
    expect(soPrivado.linhas.map(({ id }) => id)).toEqual(['3']);
  });

  it('o nome do agente só quando é o mesmo em todas as redes', () => {
    expect(nomeDoAgente(painel([]))).toBe(ANA.name);
    expect(
      nomeDoAgente(
        painel([], {
          responders: [rede(), rede({ network: 'facebook', agente: BIA })],
        })
      )
    ).toBe('');
    expect(nomeDoAgente(painel([], { responders: [] }))).toBe('');
  });

  it('a rede parada: com o comentário ligado; só no privado, a mensagem da dona ainda sai', () => {
    const parada = { responders: [rede({ motivo: 'porta_parada' })] };
    expect(
      redeParada(painel([], { ...parada, modes: ['comment'] }))
    ).toBeTruthy();
    expect(
      redeParada(painel([], { ...parada, modes: ['private'] }))
    ).toBeFalsy();
  });
});
