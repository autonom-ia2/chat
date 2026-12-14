import { oQuePrecisaDeVoce } from '../../utils/oQuePrecisaDeVoce';

// #3675 — a página calcula a fila do "precisa de você" e a passa para a gaveta (AgentePage.vue). Os specs que montam a
// gaveta sozinha passam a fila do mesmo jeito: fora da Fase 2 e no contratado, vazia.
export const comFila = props => ({
  ...props,
  fila:
    props.fila ??
    (props.fase2 && !props.somenteLeitura
      ? oQuePrecisaDeVoce({
          fontes: props.fontes,
          problemas: props.conferencias?.problemas.value || [],
          agora: props.agora ?? Date.now(),
        })
      : []),
});
