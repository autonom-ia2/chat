<script setup>
import { computed, nextTick, onMounted, ref, useId, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import AgenteBotao from '../../../agentes/components/AgenteBotao.vue';
import CampoErro from '../../../agentes/components/CampoErro.vue';
import { CLASSE_DO_CAMPO, anelDoCampo } from '../../../agentes/utils/campo';
import AvisoDeBloqueio from './AvisoDeBloqueio.vue';
import { quando } from './quando';
import { useConexaoDaCotacao } from './useConexaoDaCotacao';
import { useTrocaASenha } from './useTrocaASenha';
import AjudaDaCotacao from './AjudaDaCotacao.vue';

// #3703 PR 2 — o destaque do topo quando o Aggilizador parou de aceitar a senha de uma conexão que já cotava. Diz o
// que aconteceu e desde quando, com o campo da senha nova já aberto: a resposta fica a um toque. Três níveis
// (decisão 10): a primeira recusa; "também não aceitou" (com o aviso de que a próxima é a última); e, na 3ª seguida,
// a tela para de oferecer a tentativa até a pessoa dizer que testou no próprio Aggilizador, com o suporte ao lado.
const props = defineProps({
  // O nome do agente para "a {agente} volta a cotar"; vazio quando não há agente.
  agente: { type: String, default: '' },
  // #3703 PR 3 e 5 — o mesmo formulário em outros dois caminhos: o Aggilizador recusou sem dizer que é a senha
  // (`titulo`, `texto` e `botao` no lugar dos da senha recusada, com o suporte ao lado) e a troca a pedido, vinda do
  // "Trocou a senha?" do Desconectar (`neutro`: azul, já aberto, e Cancelar fecha o destaque).
  titulo: { type: String, default: '' },
  texto: { type: String, default: '' },
  botao: { type: String, default: '' },
  fechado: { type: Boolean, default: false },
  comAjuda: { type: Boolean, default: false },
  neutro: { type: Boolean, default: false },
  // Quando o pedido é digitar a mesma senha (o Aggilizador recusou sem dizer o motivo), o campo não é "senha nova".
  rotuloDaSenha: { type: String, default: '' },
});

const emit = defineEmits(['cancelar']);

const { t } = useI18n();
const NS = 'INSURANCE.CONEXAO_NOVA';
const base = `senha-nova-${useId()}`;

const {
  nivelDaSenha,
  recusas,
  recusadasNaVisita,
  foraDesde,
  enviando,
  erroAoTrocar,
  usuarioDigitado,
  usuarioMostrado,
  trocarSenha,
} = useConexaoDaCotacao();
const { pedidaPeloEndereco } = useTrocaASenha();

const terceira = computed(() => nivelDaSenha.value === 'terceira');
// Aberto já na recusa: quem chega aqui quer digitar a senha nova. Na 3ª, fechado até "Já testei no Aggilizador".
const aberto = ref(!terceira.value && !props.fechado);

const senha = ref('');
const usuario = ref('');
const mostrarSenha = ref(false);
const trocarUsuario = ref(false);
const faltando = ref([]);
// Quantas vezes seguidas o envio não voltou: na segunda, a tela oferece o suporte. O erro só aparece depois de um
// envio desta abertura do formulário: quem cancela e abre de novo começa limpo.
const enviosFalhos = ref(0);
// Com o formulário fechado (a 3ª recusa já contada), o erro pediria para tocar num botão que não está na tela.
const mostrarErro = computed(
  () => erroAoTrocar.value && enviosFalhos.value > 0 && aberto.value
);

// O espaço no fim da senha (copiada de algum lugar) é avisado na hora, embaixo do campo.
const senhaComEspaco = computed(() => senha.value !== senha.value.trimEnd());

const raiz = ref(null);
const tituloEl = ref(null);
const campoSenha = ref(null);
const campoUsuario = ref(null);
// O foco vai para onde a pessoa vai agir: quem usa teclado ou leitor de tela não volta ao começo da página, e no
// celular o teclado já abre no campo.
const focar = async alvo => {
  await nextTick();
  if (typeof alvo === 'string') raiz.value?.querySelector(alvo)?.focus();
  else alvo.value?.focus();
};

// Voltou de uma recusa desta visita (o "Conferindo" deu lugar a esta tela): o foco vai para o título, que diz o que
// houve. No campo, não: no celular o teclado subiria por cima do aviso.
// A troca pelo endereço (`?acao=senha`) abre já no campo: a pessoa veio digitar a senha. Na 3ª recusa o formulário
// continua fechado até "Já testei" (decisão 10): o foco vai para o título, que explica. Vale ao montar e também com o
// formulário já na tela (o endereço mudou com a aba aberta).
const atenderPedidoDoEndereco = () => {
  if (!pedidaPeloEndereco.value) return false;
  pedidaPeloEndereco.value = false;
  if (terceira.value) {
    focar(tituloEl);
  } else {
    aberto.value = true;
    focar(campoSenha);
  }
  return true;
};
watch(pedidaPeloEndereco, atenderPedidoDoEndereco);
onMounted(() => {
  if (atenderPedidoDoEndereco()) return;
  // A troca a pedido do Desconectar abre já no campo.
  if (props.neutro) focar(campoSenha);
  else if (recusadasNaVisita.value > 0) focar(tituloEl);
});
// Cada recusa nova decide de novo: na 3ª em diante o formulário fecha, mesmo depois do "Já testei".
watch(recusas, () => {
  aberto.value = !terceira.value;
  focar(tituloEl);
});

const desde = computed(() =>
  foraDesde.value
    ? t(`${NS}.SENHA.MUDOU.DESDE`, { quando: quando(t, foraDesde.value) })
    : ''
);

const titulo = computed(() => {
  if (terceira.value)
    return aberto.value
      ? t(`${NS}.SENHA.LIBERADO.TITULO`)
      : t(`${NS}.SENHA.TERCEIRA.TITULO`);
  if (nivelDaSenha.value === 'de_novo') return t(`${NS}.SENHA.DE_NOVO.TITULO`);
  return props.titulo || t(`${NS}.SENHA.MUDOU.TITULO`);
});

const texto = computed(() => {
  if (terceira.value)
    return aberto.value
      ? t(`${NS}.SENHA.LIBERADO.TEXTO`)
      : t(`${NS}.SENHA.TERCEIRA.TEXTO`);
  if (nivelDaSenha.value === 'de_novo') return t(`${NS}.SENHA.DE_NOVO.TEXTO`);
  if (props.texto) return props.texto;
  const mudou = props.agente
    ? t(`${NS}.SENHA.MUDOU.TEXTO`, { agente: props.agente })
    : t(`${NS}.SENHA.MUDOU.TEXTO_SEM_AGENTE`);
  return [desde.value, mudou].filter(Boolean).join(' ');
});

// A próxima recusa trava o formulário: na 2ª, e depois do "Já testei" na 3ª.
const avisoDeBloqueio = computed(() =>
  nivelDaSenha.value === 'mudou' ? '' : t(`${NS}.SENHA.AVISO_BLOQUEIO`)
);

const abrir = () => {
  aberto.value = true;
  focar(campoSenha);
};
const cancelar = () => {
  if (props.neutro) {
    emit('cancelar');
    return;
  }
  aberto.value = false;
  senha.value = '';
  usuario.value = '';
  trocarUsuario.value = false;
  faltando.value = [];
  enviosFalhos.value = 0;
  focar('[data-digitar-senha]');
};
// O campo abre com o usuário digitado nesta visita, para a pessoa corrigir em vez de redigitar.
const usuarioMudou = () => {
  trocarUsuario.value = true;
  usuario.value = usuarioDigitado.value;
  focar(campoUsuario);
};
const usuarioMesmo = () => {
  trocarUsuario.value = false;
  usuario.value = '';
  faltando.value = faltando.value.filter(c => c !== 'usuario');
  focar(campoSenha);
};

const mexeu = campo => {
  faltando.value = faltando.value.filter(c => c !== campo);
};

const salvar = async () => {
  const password = senha.value;
  const username = trocarUsuario.value ? usuario.value.trim() : undefined;
  faltando.value = [
    trocarUsuario.value && !username && 'usuario',
    !password && 'senha',
  ].filter(Boolean);
  if (faltando.value.length) return;
  // A senha só existe no campo enquanto a pessoa digita; se o envio não voltar, ela fica para tentar de novo.
  if (await trocarSenha({ username, password })) {
    senha.value = '';
    usuario.value = '';
    trocarUsuario.value = false;
    enviosFalhos.value = 0;
  } else {
    enviosFalhos.value += 1;
  }
};

const CAMPO = CLASSE_DO_CAMPO;
</script>

<template>
  <div
    ref="raiz"
    data-senha-recusada
    :data-nivel="nivelDaSenha"
    :data-aberto="aberto ? 'sim' : 'nao'"
    class="flex flex-col gap-4 p-5 shadow-sm sm:flex-row sm:items-start rounded-2xl bg-n-solid-1 text-n-slate-12"
  >
    <span
      aria-hidden="true"
      class="flex items-center justify-center rounded-xl shrink-0 size-10"
      :class="
        neutro ? 'bg-n-blue-3 text-n-blue-11' : 'bg-n-ruby-3 text-n-ruby-11'
      "
    >
      <span class="i-lucide-key-round size-5" />
    </span>
    <div class="flex flex-col flex-1 gap-2 min-w-0">
      <h2
        :id="`${base}-titulo`"
        ref="tituloEl"
        tabindex="-1"
        class="m-0 text-base font-semibold focus:outline-none"
      >
        {{ titulo }}
      </h2>
      <!-- Um problema por vez: se o envio não voltou, a caixa do erro toma o lugar da explicação (o título fica). Só
        a explicação ou o erro são lidos como alerta; o título e o formulário, não. -->
      <div
        v-if="mostrarErro"
        data-erro-ao-trocar
        role="alert"
        class="flex items-start w-full max-w-xl gap-3 p-4 rounded-2xl bg-n-ruby-2 ring-1 ring-inset ring-n-ruby-6"
      >
        <span
          aria-hidden="true"
          class="i-lucide-circle-alert size-5 shrink-0 text-n-ruby-11"
        />
        <div class="flex flex-col items-start gap-1 min-w-0">
          <p class="m-0 text-base font-semibold text-n-slate-12">
            {{ t(`${NS}.SENHA.FORM.ERRO.TITULO`) }}
          </p>
          <p class="m-0 text-sm text-n-slate-12">
            {{ t(`${NS}.SENHA.FORM.ERRO.TEXTO`) }}
          </p>
          <!-- Na 2ª vez, o suporte como link: o botão principal continua à vista no celular. -->
          <AjudaDaCotacao
            v-if="enviosFalhos > 1"
            data-erro-de-novo
            motivo="NAO_CONECTOU"
            variante="link"
            :rotulo="t(`${NS}.FORM.ERRO.AJUDA`)"
          />
        </div>
      </div>
      <p
        v-else
        :role="neutro ? undefined : 'alert'"
        class="m-0 text-sm text-n-slate-11"
      >
        {{ texto }}
      </p>

      <form
        v-if="aberto"
        data-form-senha-nova
        :aria-labelledby="`${base}-titulo`"
        class="flex flex-col w-full max-w-xl gap-4 mt-1"
        novalidate
        @submit.prevent="salvar"
      >
        <AvisoDeBloqueio v-if="avisoDeBloqueio" :texto="avisoDeBloqueio" />

        <!-- O usuário vem antes da senha, como em todo login. -->
        <div v-if="trocarUsuario" class="flex flex-col gap-1 mt-2">
          <label
            :for="`${base}-usuario`"
            class="text-sm font-medium text-n-slate-12"
          >
            {{ t(`${NS}.FORM.USUARIO`) }}
          </label>
          <input
            :id="`${base}-usuario`"
            ref="campoUsuario"
            v-model="usuario"
            data-campo-usuario-novo
            type="text"
            autocomplete="off"
            autocapitalize="none"
            autocorrect="off"
            spellcheck="false"
            :disabled="enviando"
            :aria-invalid="faltando.includes('usuario') ? 'true' : 'false'"
            :aria-describedby="
              faltando.includes('usuario') ? `${base}-usuario-erro` : undefined
            "
            :class="[CAMPO, anelDoCampo(faltando.includes('usuario'))]"
            @input="mexeu('usuario')"
          />
          <CampoErro
            v-if="faltando.includes('usuario')"
            :id="`${base}-usuario-erro`"
            :texto="t(`${NS}.SENHA.FORM.FALTA_USUARIO`)"
          />
          <!-- Logo abaixo do campo: desfaz o "Trocar o usuário" e volta ao usuário guardado. -->
          <button
            type="button"
            data-usuario-mesmo
            class="self-start p-0 text-sm font-medium bg-transparent border-0 rounded min-h-11 text-n-blue-11 hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
            :disabled="enviando"
            @click="usuarioMesmo"
          >
            {{ t(`${NS}.SENHA.FORM.USUARIO_MESMO`) }}
          </button>
        </div>
        <div v-else class="flex flex-wrap items-center gap-x-3">
          <span
            v-if="usuarioMostrado"
            data-mesmo-usuario
            class="text-sm text-n-slate-12"
          >
            {{
              t(`${NS}.SENHA.FORM.MESMO_USUARIO`, {
                usuario: usuarioMostrado,
              })
            }}
          </span>
          <button
            type="button"
            data-usuario-mudou
            class="p-0 text-sm font-medium bg-transparent border-0 rounded min-h-11 text-n-blue-11 hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
            :disabled="enviando"
            @click="usuarioMudou"
          >
            {{ t(`${NS}.SENHA.FORM.USUARIO_MUDOU`) }}
          </button>
        </div>

        <div class="flex flex-col gap-1">
          <label
            :for="`${base}-senha`"
            class="text-sm font-medium text-n-slate-12"
          >
            {{ rotuloDaSenha || t(`${NS}.SENHA.FORM.SENHA`) }}
          </label>
          <div class="relative">
            <input
              :id="`${base}-senha`"
              ref="campoSenha"
              v-model="senha"
              data-campo-senha-nova
              :type="mostrarSenha ? 'text' : 'password'"
              autocomplete="off"
              autocapitalize="none"
              autocorrect="off"
              spellcheck="false"
              class="pe-12"
              :disabled="enviando"
              :aria-invalid="faltando.includes('senha') ? 'true' : 'false'"
              :aria-describedby="
                [
                  faltando.includes('senha') && `${base}-senha-erro`,
                  senhaComEspaco && `${base}-senha-espaco`,
                ]
                  .filter(Boolean)
                  .join(' ') || undefined
              "
              :class="[CAMPO, anelDoCampo(faltando.includes('senha'))]"
              @input="mexeu('senha')"
            />
            <button
              type="button"
              data-mostrar-senha-nova
              :aria-label="
                mostrarSenha
                  ? t(`${NS}.FORM.ESCONDER`)
                  : t(`${NS}.FORM.MOSTRAR`)
              "
              :aria-pressed="mostrarSenha ? 'true' : 'false'"
              :aria-controls="`${base}-senha`"
              :disabled="enviando"
              class="absolute inset-y-0 grid p-0 end-0 w-11 place-items-center rounded-e-xl text-n-slate-11 hover:text-n-slate-12 disabled:opacity-60 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
              @click="mostrarSenha = !mostrarSenha"
            >
              <span
                class="size-5"
                :class="mostrarSenha ? 'i-lucide-eye-off' : 'i-lucide-eye'"
                aria-hidden="true"
              />
            </button>
          </div>
          <CampoErro
            v-if="faltando.includes('senha')"
            :id="`${base}-senha-erro`"
            :texto="t(`${NS}.SENHA.FORM.FALTA_SENHA`)"
          />
          <p
            v-if="senhaComEspaco"
            :id="`${base}-senha-espaco`"
            data-senha-com-espaco
            class="flex items-start gap-2 m-0 text-sm text-n-slate-11"
          >
            <span
              aria-hidden="true"
              class="i-lucide-info size-4 mt-0.5 shrink-0 text-n-amber-11"
            />
            {{ t(`${NS}.FORM.ESPACO_NO_FIM`) }}
          </p>
        </div>

        <div class="flex flex-wrap gap-3">
          <AgenteBotao
            data-salvar-senha
            type="submit"
            tamanho="lg"
            :carregando="enviando"
            :rotulo-carregando="t(`${NS}.SENHA.FORM.SALVANDO`)"
          >
            {{ t(`${NS}.SENHA.FORM.SALVAR`) }}
          </AgenteBotao>
          <AgenteBotao
            data-cancelar-senha
            variante="fantasma"
            tamanho="lg"
            :desabilitado="enviando"
            @click="cancelar"
          >
            {{ t(`${NS}.SENHA.FORM.CANCELAR`) }}
          </AgenteBotao>
        </div>
        <p class="flex items-start gap-2 m-0 text-sm text-n-slate-11">
          <span
            aria-hidden="true"
            class="i-lucide-lock size-4 mt-0.5 shrink-0 text-n-slate-11"
          />
          {{ t(`${NS}.FORM.COFRE`) }}
        </p>
      </form>

      <div v-else class="flex flex-wrap gap-3 mt-1">
        <AgenteBotao data-digitar-senha tamanho="lg" @click="abrir">
          {{
            terceira
              ? t(`${NS}.SENHA.TERCEIRA.BOTAO`)
              : botao || t(`${NS}.SENHA.MUDOU.BOTAO`)
          }}
        </AgenteBotao>
        <AjudaDaCotacao
          v-if="terceira || comAjuda"
          :motivo="terceira ? 'SENHA' : 'RECUSADO'"
        />
      </div>
    </div>
  </div>
</template>
