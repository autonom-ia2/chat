import { ACESSO_USUARIO_E_SENHA } from '../../constants/contratados';
import AcessoDaSeguradoraForm from './AcessoDaSeguradoraForm.vue';

// #3273 — o formulário do passo 2 (o acesso ao fornecedor) de cada jeito de cadastrar o acesso, pela chave `acesso`
// do descritor do modelo (constants/contratados.js). A GavetaDoContratado escolhe por aqui; o spec dos descritores
// confere que todo modelo aponta para um formulário deste mapa.
export const FORMULARIOS_DO_ACESSO = {
  [ACESSO_USUARIO_E_SENHA]: AcessoDaSeguradoraForm,
};
