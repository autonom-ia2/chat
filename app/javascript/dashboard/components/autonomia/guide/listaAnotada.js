import { ref } from 'vue';

// #4082 — o que está aberto e o que está riscado na lista do que o Guia anotou. As respostas da mesma conversa dividem
// uma só: a lista que reaparece mais abaixo traz a correção que ela começou e o "Desfazer" do que apagou.
export const novaListaAnotada = () => ({
  memorias: ref({ pessoais: [], corretora: [] }),
  podeEditarCorretora: ref(false),
  // Já chegou alguma vez: a próxima abre com o que se sabe e se atualiza por trás.
  carregou: ref(false),
  carregando: ref(true),
  // A primeira busca é uma só, mesmo com duas partes na tela.
  carregamento: ref(null),
  falhou: ref(false),
  editando: ref(null),
  rascunho: ref(''),
  salvando: ref(false),
  erro: ref(''),
  salvamento: ref(null),
});
