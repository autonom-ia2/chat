<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import AgenteBotao from '../AgenteBotao.vue';
import { faixaDoPlano } from '../../utils/planoDoContratado';

// #3270 — a faixa do período grátis no topo da página do agente contratado (nas cores do Banner do painel). O estado, as datas e
// o preço vêm do servidor (`contratado.plano`, `Contratados::Gratis.para_tela`).
// #3719 PR 2 — a faixa ganha o que fazer (decisões 5, 6 e 11):
// - nos dias grátis e na pausa: "OK, quero continuar" (abre a confirmação da cobrança);
// - com o OK: "Tudo certo", com "Parar a cobrança"; pagando, uma linha discreta com o preço e "Parar a cobrança";
// - depois de parar: até quando atende, com "Continuar com {nome}".
// Quem não administra a conta não toca em nada: lê quem resolve (os nomes de quem administra) e um recado pronto
// para copiar, como na Conexão. A pausa e o último dia são alerta (`role="alert"`); o resto, aviso (`status`).
const props = defineProps({
  plano: { type: Object, required: true },
  nome: { type: String, default: '' },
  admin: { type: Boolean, default: false },
  quemResolve: { type: Array, default: () => [] },
  voltou: { type: Boolean, default: false },
  // O recado manda para a página Cotação, onde fica o botão do Agente de Cotação (#3719 PR 3c).
  naCotacao: { type: Boolean, default: false },
  // #3807: na pausa com a senha recusada, os dois passos juntos no cartão (só onde o passo da senha leva ao campo).
  comPassos: { type: Boolean, default: false },
  // #3807: o cartão está na aba Conexão, com o campo da senha logo abaixo: o passo 2 aponta para ele, sem botão.
  senhaAbaixo: { type: Boolean, default: false },
  // #3807: o cartão está na aba Conexão: o passo 2 fica sem o botão que traria a pessoa para onde ela já está.
  naConexao: { type: Boolean, default: false },
  // #3912 PR 3: o plano sem agente (a Prospecção) fala das buscas novas, não de quem atende (`comProprio`).
  proprio: { type: String, default: '' },
});

// `senha` (#3807): o passo 2 do cartão da pausa, digitar a senha nova do Aggilizador (a página da Cotação leva à Conexão).
const emit = defineEmits(['acao', 'senha']);

const { t, te, locale } = useI18n();

const faixa = computed(() =>
  faixaDoPlano(t, props.plano, locale.value, {
    nome: props.nome,
    admin: props.admin,
    quemResolve: props.quemResolve,
    voltou: props.voltou,
    naCotacao: props.naCotacao,
    comPassos: props.comPassos,
    senhaAbaixo: props.senhaAbaixo,
    naConexao: props.naConexao,
    te,
    proprio: props.proprio,
  })
);

// As cores do Banner do painel. O Banner embrulha o conteúdo num bloco do tamanho do texto; a faixa precisa da largura
// toda para o botão ficar à direita (no celular, embaixo).
// O texto é sempre slate-12: o 11 de cada cor sobre o fundo 3 fica abaixo do contraste AA no tema claro (#3719 PR 3c,
// diretor de arte). A cor da faixa fica no fundo, na borda e no ícone.
const COR = {
  slate: 'bg-n-slate-3 border-n-slate-4 text-n-slate-12',
  amber: 'bg-n-amber-3 border-n-amber-4 text-n-slate-12',
  teal: 'bg-n-teal-3 border-n-teal-4 text-n-slate-12',
  blue: 'bg-n-blue-3 border-n-blue-4 text-n-slate-12',
};
const COR_DO_ICONE = {
  slate: 'text-n-slate-11',
  amber: 'text-n-amber-11',
  teal: 'text-n-teal-11',
  blue: 'text-n-blue-11',
};

// Na pausa da Cotação, a faixa é o cartão do topo da página, igual ao da suspensão (#3719 PR 3c).
const CARTAO =
  'p-5 rounded-2xl shadow-sm bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-weak';

// Copiar o recado: deu certo, ou não deu (aí o recado continua na tela para copiar à mão).
const copia = ref('');
const copiar = async () => {
  try {
    await copyTextToClipboard(faixa.value.recado);
    copia.value = 'ok';
  } catch {
    copia.value = 'falhou';
  }
};
</script>

<template>
  <p
    v-if="faixa.discreta"
    :data-faixa-plano="faixa.situacao"
    role="status"
    class="flex items-start gap-2 m-0 text-sm text-n-slate-11"
  >
    <span
      class="mt-0.5 size-4 shrink-0"
      :class="faixa.icone"
      aria-hidden="true"
    />
    <span>
      {{ faixa.texto }}
      <button
        v-if="faixa.acao"
        type="button"
        data-acao-plano="parar"
        class="inline-flex items-center min-h-11 -my-3.5 px-1 text-sm font-medium underline rounded-md text-n-slate-12 hover:text-n-slate-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
        @click="emit('acao', faixa.acao)"
      >
        {{ faixa.rotuloAcao }}
      </button>
    </span>
  </p>
  <div
    v-else
    :data-faixa-plano="faixa.situacao"
    :role="faixa.papel"
    :data-cartao="faixa.cartao || undefined"
    :class="
      faixa.cartao
        ? CARTAO
        : `px-4 py-3 text-sm border rounded-xl ${COR[faixa.cor]}`
    "
  >
    <div
      class="flex flex-col w-full gap-3"
      :class="faixa.cartao ? '' : 'sm:flex-row sm:items-center'"
    >
      <span
        class="flex items-start flex-1 text-base"
        :class="faixa.cartao ? 'flex-col gap-4 sm:flex-row' : 'gap-2'"
      >
        <span
          v-if="faixa.cartao"
          class="flex items-center justify-center rounded-xl size-11 shrink-0 bg-n-amber-3 text-n-amber-11"
          aria-hidden="true"
        >
          <span class="size-5" :class="faixa.icone" />
        </span>
        <span
          v-else
          class="mt-0.5 size-5 shrink-0"
          :class="[faixa.icone, COR_DO_ICONE[faixa.cor]]"
          aria-hidden="true"
        />
        <span class="flex flex-col min-w-0 gap-1">
          <strong
            v-if="faixa.titulo"
            class="font-semibold"
            :class="faixa.cartao ? 'text-lg' : ''"
          >
            {{ faixa.titulo }}
          </strong>
          <span :class="faixa.cartao ? 'text-n-slate-11' : ''">
            {{ faixa.texto }}
          </span>
          <span v-if="faixa.pedido" data-pedido-plano class="mt-1">
            {{ faixa.pedido }}
          </span>
          <span
            v-if="faixa.recado"
            data-recado-plano
            class="block p-3 mt-1 text-sm rounded-xl bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-weak"
          >
            {{ faixa.recado }}
          </span>
          <span v-if="faixa.recado" class="flex flex-wrap items-center gap-2">
            <AgenteBotao
              data-copiar-recado
              :variante="faixa.cartao ? 'primario' : 'contorno'"
              :tamanho="faixa.cartao ? 'lg' : 'md'"
              icone="i-lucide-copy"
              @click="copiar"
            >
              {{ t('AGENTS.CONTRATADOS.PLANO.FAIXA.COPIAR') }}
            </AgenteBotao>
            <span
              v-if="copia"
              role="status"
              :data-copia="copia"
              class="text-sm"
            >
              {{
                copia === 'ok'
                  ? t('AGENTS.CONTRATADOS.PLANO.FAIXA.COPIADO')
                  : t('AGENTS.CONTRATADOS.PLANO.FAIXA.NAO_COPIOU')
              }}
            </span>
          </span>
          <ol
            v-if="faixa.cartao && faixa.passos && faixa.acao === 'aceitar'"
            data-passos-plano
            role="list"
            class="flex flex-col gap-5 p-0 m-0 mt-3 list-none"
          >
            <li class="flex items-start gap-3">
              <span
                class="flex items-center justify-center text-sm font-semibold rounded-full size-7 shrink-0 bg-n-brand text-white"
                aria-hidden="true"
              >
                <!-- eslint-disable-next-line @intlify/vue-i18n/no-raw-text -->
                {{ 1 }}
              </span>
              <span class="flex flex-col items-start min-w-0 gap-2">
                <span class="font-medium">{{ faixa.passos.ok }}</span>
                <AgenteBotao
                  data-acao-plano="aceitar"
                  tamanho="lg"
                  @click="emit('acao', faixa.acao)"
                >
                  {{ faixa.rotuloAcao }}
                </AgenteBotao>
                <span data-preco-plano class="text-sm text-n-slate-11">
                  {{ faixa.preco }}
                </span>
              </span>
            </li>
            <li class="flex items-start gap-3">
              <span
                class="flex items-center justify-center text-sm font-semibold rounded-full size-7 shrink-0 bg-n-brand text-white"
                aria-hidden="true"
              >
                <!-- eslint-disable-next-line @intlify/vue-i18n/no-raw-text -->
                {{ 2 }}
              </span>
              <span class="flex flex-col items-start min-w-0 gap-2">
                <span data-passo-senha-texto class="font-medium">
                  {{ faixa.passos.senha }}
                </span>
                <AgenteBotao
                  v-if="faixa.passos.botaoSenha"
                  data-passo-senha
                  variante="contorno"
                  tamanho="lg"
                  icone="i-lucide-key-round"
                  @click="emit('senha')"
                >
                  {{ faixa.passos.botaoSenha }}
                </AgenteBotao>
                <span
                  v-if="faixa.passos.notaSenha"
                  class="text-sm text-n-slate-11"
                >
                  {{ faixa.passos.notaSenha }}
                </span>
              </span>
            </li>
          </ol>
          <span
            v-else-if="faixa.cartao && faixa.acao === 'aceitar'"
            class="flex flex-col items-start gap-2 mt-3"
          >
            <AgenteBotao
              data-acao-plano="aceitar"
              tamanho="lg"
              @click="emit('acao', faixa.acao)"
            >
              {{ faixa.rotuloAcao }}
            </AgenteBotao>
            <span data-preco-plano class="text-sm text-n-slate-11">
              {{ faixa.preco }}
            </span>
          </span>
        </span>
      </span>
      <AgenteBotao
        v-if="!faixa.cartao && faixa.acao === 'aceitar'"
        data-acao-plano="aceitar"
        :variante="faixa.okEmContorno ? 'contorno' : 'primario'"
        class="shrink-0"
        @click="emit('acao', faixa.acao)"
      >
        {{ faixa.rotuloAcao }}
      </AgenteBotao>
      <button
        v-else-if="faixa.acao === 'parar' && faixa.pararDiscreto"
        type="button"
        data-acao-plano="parar"
        data-parar-discreto
        class="inline-flex items-center self-start sm:self-center min-h-11 px-1 text-sm font-medium underline rounded-md shrink-0 text-n-slate-12 hover:text-n-slate-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
        @click="emit('acao', faixa.acao)"
      >
        {{ faixa.rotuloAcao }}
      </button>
      <AgenteBotao
        v-else-if="faixa.acao === 'parar'"
        data-acao-plano="parar"
        variante="contorno"
        class="shrink-0"
        :class="{ 'max-sm:self-start max-sm:ms-7': faixa.pararCurto }"
        @click="emit('acao', faixa.acao)"
      >
        {{ faixa.rotuloAcao }}
      </AgenteBotao>
    </div>
  </div>
</template>
