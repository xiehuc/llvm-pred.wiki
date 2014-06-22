=================
llvm cookbook
=================

.. include:: definitions.rst

:author: xiehuc <xiehuc@gmai.com>

.. include:: <isoamsa.txt>

.. contents::

.. raw:: latex

   \newpage

语言篇
=======

Q: 如何理解LLVM的Value
------------------------

    A: LLVM的变量Value 是SSA形式的。因此一个Value的值就是赋值的那条语句。例如::

        %i1 = 1 
        %i2 = add %i1, 2

    那么%i1变量的名字叫做i1,%i1变量的值为1,并且其它使用%i1的地方都可以直接替换
    为1。%i2变量的名字叫做i2,%i2变量的值为add %i1,2 是一条指令。同时它也可以表
    述为 add 1,2 也就是 3 。

Q: 如何追溯源代码?
--------------------

    A: 需要编译的时候编译debug符号信息(``-g``),之后,llvm每行后面都会有一些
    ``!dbg !<num>`` 的元数据(metadata), LLVM的 debug_ 信息格式比较复杂,大概
    debug元数据如下::

        !837 = metadata !{i32 250, i32 0, metadata !65, null}

    记录了 local information , 其含义分别为 *line number, column number,
    scope, and original scope* . 重要的是行数, scope又是一个元数据节点,记录了更
    详细的信息,并且根据记录的种类不同,其格式也不同.反正我是没看懂了.(拿到行号就
    万事OK了,其它的都是渣渣).

    .. _debug: http://llvm.org/docs/SourceLevelDebugging.html

代码篇
=======

Q: 如何创建一条指令(Instruction)？
-----------------------------------

    A: 创建指令的方法比较多 [url__] ,从上到下越来越高级

        -   可以使用 ``new Instruction(...)`` ，对于所有的类型都能创建。
        -   可以使用 ``Instruction::Create(...)`` ，一些指令集合(如CastInst)有
            创建的类函数，但通常第一个参数是Type(如BitCastInst)，用于表示创建的
            具体的指令。
        -   可以使用 ``IRBuilder::CreateInstruction(...)``,对于所有的类型都能够
            创建,IRBuilder主要是做了一些额外的常数优化,即自动计算常数表达式.如
            果是想插入自己写的指令的话,常常会因为把指令优化成常数了而插入不成功
            ,这个时候就需要用上面的2种方法手动创建.

    __ http://llvm.org/docs/ProgrammersManual.html#creating-and-inserting-new-instructions

Q: 如何插入一条指令?
-----------------------

    A:  插入指令的方法比较多,基本上可以分为显式插入和隐式插入

        -   在某条指令后插入: ``basicblock->getInstList().insert(inst,newInst);``
        -   在某个BasicBlock的末尾插入: ``basicblock->getInstList().push_back(newInst);``
            通常,为了简化,在创建的时候最后一个参数传入某个BasicBlock,则是表明在
            在BasicBlock的末尾插入,但是由于经常修改的是已经建立好的BB,最后一条
            指令是结束语句,所以插入的指令都是不可到达的.所以这个不太常用.
        -   在某个指令前插入: ``new Instruction(...,inst);`` 最后一个参数传入的
            是指令,只有创建的第一种方法有这个原型,其它的方法只能传入BasicBlock,
            故只能在末尾插入.
        -   IRBuilder专门可以使用 ``IRBuilder::setInsertPoint`` 来控制插入点.

Q: 如何创建自己的Analysis Pass?
--------------------------------

   A: 根据使用方式的不同, 注册Analysis Pass的方法有些差异. 一般而言我们可以写出
   来了之后用 ``opt -load`` 来加载so,并扩展其功能,这种方法比较好,另外一种是直接
   作为头文件提供给使用者调用.

   前者在写完了pass class之后,需要使用 ``static RegisterPass<PassType>
   X(ArgName,ArgDesc,...)`` 它实际上是创建了一个全局变量,并且在创建的时候执行了
   额外的一些代码(构造函数),并把注册Pass的代码加入其中.因此是自动注册的.特别适
   合 ``opt -load`` 方式(因为此时没有其它的时机执行注册代码),如果还需要把它加入
   某个AliasGroup中.则完整代码是::

      static RegisterPass<PassType> X(...);
      static RegisterAliasGroup<AGType> Y(X);

   表示把刚注册了的X加入到AGType(如 *AliasAnalysis* )中.

   后者使用 ``INITIAL_AG_PASS(PassType,AGType,...)`` ,这类代码常见于llvm的源代
   码中. 但是这个宏展开出来之后只是定义了两个函数,没有调用,调用的地方在llvm源码
   的一个初始化函数中统一执行的. 由于初始化函数编译的时候已经确定了,没有办法再
   追加,所以需要手工调用一下展开的函数.这种适合头文件方式,也就是main函数是我们
   写的,因此可以执行初始化代码.

   总的说来,推荐第一种方式.

Q: 什么是Statistic类?
-----------------------

    A: Statistic_ 类是用于提供一种途径,来输出LLVM编译期间的一些数据,如指令的统
    计信息.也就是说在编译的时候就可以确定所有的数据了.和 profiling 概念还是不一
    样的.

    .. _Statistic: http://llvm.org/docs/ProgrammersManual.html#the-statistic-class-stats-option

Q: 为何LLVM都使用c++而libprofile_rt要使用c?
---------------------------------------------

    A: 主要是为了增强适用性,如果libprofile_rt用c++,对于c++程序而言自然没有问题,
    对于c程序,由于动态链接libprofile_rt,会间接依赖libstdc++,本来程序是c的还要强
    制链接c++的库,不是有些本末倒置么!

.. _`profiling-format`:

Q: llvmprof.out的格式
-----------------------

    A:  该部分代码在 ``libprofile`` 目录下.首先是argument info,是所有的prof种类
    都有的.首先在main函数里面插入start_profiling函数,在其中会调用save_arguments
    保存运行时参数,然后在getOutFile的时候,会首先写入这些参数.

    之后,根据不同的profiling类型,其格式不同.比如edge profiling,会插入profiling
    类型(EdgeInfo,int长度),数组长度(int型),数组内容.edge profiling,首先扫描一遍
    代码,计算出一共有多少个basicblock,这个数组的长度则是固定的.如果是执行了某个
    basicblock,那只要在映射的数组中加1即可.当读取的时候,只要保证重新生成这个映
    射保持顺序不变,则可以把数据还原出来.

Q: LLVM读取llvmprof.out的过程
--------------------------------

    #.  首先创建ProfileInfoLoaderPass,在其中会生成一个ProfileInfoLoader
    #.  ProfileInfoLoader,负责读取llvmprof.out的原始数据,它只是简单的把信息读取
        到内存保留最基本的格式,不做进一步的整理.
    #.  之后回到之前的Pass,由于这个Pass继承自ProfileInfo,所以可以简单理解为
        ProfileInfo,它会继续把原始数据加工成便于运算的结构体(定义于
        ProfileInfo.h ).看需要提供怎样的服务就需要怎样的数据结构,大部分
        profiling都是用一个map并且第一个参数是Function类型(第二个参数可能是简单
        的double,或者是复杂的数组),这是由于这些profiling在创建的时候是迭代函数,
        再迭代basicblock的方式创建的.每次使用相同的迭代方式,迭代的顺序就是一样
        的,所以在写入的时候和读取的时候能工成功的建立正确的映射.
    #.  最后,外部程序include ``"ProfileInfo.h"`` ,通过getAnalysis<ProfileInfo>,
        会得到上面建立好的结构,然后通过ProfileInfo中定义的接口来访问数据.

实现篇
=======

.. note:: 
   该部分讲述了扩展的 `llvm-prof`__ 库和 llvm-pred 的所有细节的实现, 重要程度非
   常高

   __  https://github.com/xiehuc/llvm-prof

Q: ValueProfiling的实现
------------------------

    #.  **ValueProfiling的输出格式**

        首先一般通常的Profiling就是由一个定长大数组组成的,数组元素是某个统计的
        计数器,而ValueProfiling为了记录每次的值,除了需要大数组记录经过次数之外,
        还需要在其尾部追加很多段不定长的数组,用于记录捕获到的每个值的内容,例如
        下面的定义形式(不是最终的格式)::

            {|3|2|1|}{|9|8|7|}{|5|4|}{|2|}

        表示记录的三个Value,分别捕获到的次数是3,2,1,其中第一个数的完整内容是
        9,8,7,第二个数的内容是5,4,以此类推.由于大数组中的和指定了所有数的实际长
        度,所以可以通过循环来读取所有完整的内容.
        
        实际上,每个数捕获到的次数可能会很多,所以还是会造成可观的内存消耗,因此每
        个捕获的类型选用int32型而不是int64类型,从而降低内存压力.

        首先,捕获的次数使用Profiling的 `标准格式 <profiling-format_>`_ 

        对捕获的值的内容,我们使用自定义的格式,为了保证能够顺利的切分出不同的数
        组 --- 先写入数组长度,再写入flag,再写入数组内容(捕获到的值).因此整个的
        组织是::

            {...Counters...} //记录捕获的次数
            {|count|flag|{... content ...}   //Value1的内容
             |count|flag|{... content ...}   //Value2的内容
             |count|flag|{... content ...}}  //Value3的内容

        其中长度是包含flag和内容数组的长度(即不包含自身).flag用于区分一些特殊标
        记,如数据压缩格式等等.

        数据压缩是一个很重要的内容,有效的压缩形式不仅节省内存占用,还加快CPU处理
        速度,是十分必要的. 现在使用两种压缩形式:

        +  *CONSTANT_COMPRESS* : 对于常数,我们不需要记录它的值数组,因为能够从源
           代码中找到,只需要记录捕获的次数,就能够重新生成整个数组.

        +  *RUN_LENGTH_COMPRESS* : 游程编码,默认启用,可以在编译时关闭.由于很多
           捕获到的数据都是不变的只有一个值,这个时候使用游程编码则非常的简单有
           效,在content中首先写入实际的值,再写入重复的次数,就完成了游程编码了.
           如果对于经常变化的游程为1的数据,游程编码的浪费率为100%,但是除此之外
           都能够保证至少不浪费,考虑到大量的重复次数很大的数都是不变的,所以还是
           非常可靠的.

    #.  **ValueProfiling的插桩**
    
        ValueProfiling的插桩分为两个部分,首先是需要 *选中* 那些感兴趣的Value,使
        用 ``insertValueTrap`` 函数插入一个函数调用
        ``llvm_profiling_trap_value`` ,该函数的作用是保证在运行时将value的值复
        制出来保存到内存中,同时还保持了一个计数器从而统计一共有多少要捕获的
        Value,另外一个部分则是使用 ``runOnModule`` 在main函数中插入初始化函数,
        这里正好使用第一步统计出来的数量信息,直接在ir中创建一个大数组
        (GlobalValue).它的实现并不困难,可以参考LLVM中的源码.
        
        需要额外说明的是这里有两种思路,一种是通过LLVM的一点一点的创建ir,把实际
        的代码直接写入bitcode中,另外一种是使用c语言事先在libprofile中写好.实际
        上从难以程度来将后者完爆前者,c语言自然是容易的.从实际的运算结果上来看两
        者也都是正确的.但是LLVM的一些profiling选择使用前者来作为实现基础,是从效
        率方面考虑的,毕竟有些就是测量执行时间,如果是加入了太多的函数调用,其影响
        是比较可观的,而直接 *内联* 在ir中自然快许多.

        在LLVM的Profiling框架中都会包含一个在ir中内联的全局大数组变量,并且是不
        可少的(长度信息从它读取),至于Profiling的其它部分的实现,我们为了简化,就
        选择了事先在libprofile里面写好的方式.因为里面要操作链表,直接用LLVM构建
        ir则会非常困难,并且我们的目的是捕获Value,即使拖慢了程序的执行速度也没有
        关系,反正数值还是一样的.

        对于常数,我们需要保持计数器的增长,但是不用捕获其内容,所以在
        ``llvm_profiling_trap_value`` 中添加了一个参数用于标识是否为常数,如果是
        的话,只增长其计数器而不执行捕获部分的代码.因此计数器的数大于等于实际写
        入的数据.为了正确的读取数据的确定长度需要使用另外一组计数器和实际写入的
        数据保持一致.

    #.  **ValueProfiling的内存组织**

        前面插桩完成之后,就可以编译连接,动态运行了,前面说道信息有两部分,第一部
        分大数组是定长的,没有问题.关键是后面是一个不定长的,这里使用了链表来实现
        内存组织,对每个要捕获的Value都建立一个链表::

            |3|--->|7|->|8|->|9|
            |2|--->|4|->|5|
            |1|--->|2|

        插入方向是头插,每个元素只有一个int型的内容和next指针.
        
        通常链表还是有很大弊端,1是内容浪费比较严重,next指针长度就是int的2倍,导
        致了浪费了200%的内存空间.并且频繁的调用malloc也非常的不好. 所以这里使用
        了 *trunk* 来解决这种问题,其思路非常简单. 申请空间按块大小(默认100)来
        做,每 *trunk_size* 个数据共用这一个块,写满了再去申请下一个块,所以这个时
        候next指针的浪费率为 :math:`\frac 1 {trunk\_size}` 已经完全無問題了.

        当程序执行完了,就在内存中建立了一个非常大的链表,并且方向是反的,我们在退
        出的时候会触发一个函数,在这时由于已经有了每个Value的次数了.所以就可以建
        立足够长的buffer,并且将内容逆序赋值到buffer中,再写完了长度和flag之后一
        次性的写入内存,从而将顺序颠倒回来,并且增加写入时的io效率.

        对于数据压缩则在trunk内写入压缩后的格式,常数压缩则不写入,游程压缩则每次
        写入2个数.

    #.  **ValueProfiling的读取**

        和其它Profiling不同,ValueProfiling不是全局有效的,所以不能像其他
        Profiling一样通过相同的遍历顺序来建立映射,因此,它是通过试图找寻
        ``llvm_profiling_trap_value`` 这个函数调用的指令,来建立的映射,因为该指
        令的第一个参数是index,第二个参数是Value,就可以建立[index] |srarr| inst 
        这样的映射了.然后加上llvmprof.out中的数据,其格式为[index] |srarr|
        {num,contents},因此就可以联立起来消除index,从而建立[inst] |srarr|
        {num,contents}的数据结构,于是读取完成.
        
        为了方便叙述,需要先定义一些名称:

        +  *trapedValue* : 指的 [inst] ,是那条Call语句,作为主键,能够方便的找到
           其他内容(index,value等),还能够通过 getParent() 找到所在的位置.
        +  *trapedTarget* : 指的是 [value], 是经过 *castoff* [#]_ 之后的结果.有
           些value是常数,在LLVM中相等的常数指向同一个对象,所以以前用它作为map的
           主键时导致了数据冲突从而覆盖了一些数据.造成数据不完整,现在改用
           trapedValue 做主键之后则没有这些问题了.
        +  *trapedIndex* : 指 [index]

    #.  **ValueProfiling的访问时内存结构**

        根据上面的内容,使用一个map<CallInst*,ValueInfo>来记录所有的信息,其中
        ValueInfo是一个结构体,包含了num,contents. contents的类型是vector<int>记
        录了压缩格式的捕获的所有的值的内容. 常数的contents为空.当需要使用的时候
        使用 ``getValueContent()`` 来临时生成完整的数组以便使用.
        
        判断value是否为常数可以使用 ``isa<Constant>(getTrapedTarget())`` 必须使
        用getTrapedTarget,因为它返回castoff之后的结果,在castoff之前可能不是指向
        真正的常数而是只想的cast语句(一定是一个变量),造成判断失误.

    #.  Trick: 如何在Pass中使用ValueProfiling:

        ValueProfiling的使用顺序是:在其它Pass中调用trap_value插入捕获的桩,然后
        在ValueProfilerPass中就能够知道计数器的长度, 从而在main函数中插桩. 但是
        这里一个隐含的问题是: 不能使用getAnalysis来获取ValueProfiler, 因为
        ValueProfiler一定是在最后一个. 实际上可以分成两个Pass, 一个是
        ValueTraper, 在所有Pass之前, 不做任何事情. 一个是ValueProfiler, 在所有
        Pass之后,可以读取ValueTraper的数据.

        不过这里使用了另一种实现方法: 类变量, 将所有的变量提升为static范围, 然
        后就可以任意的使用了. 但是LoopCycleSimply能够自由的选择是否插桩. 所以以
        前又增加了一个ValueTrap的cl::opt参数. 然后调用方法是: ``-Value-Trap
        -loop-cycle-simplify -insert-value-profiling``

        可以看到,Value-Trap一定是和insert-value-profiling成对出现的. 这样写着有
        些麻烦, 所以在最近通过更新技术, 将Value-Trap给去掉了. 关键在于增加了
        ValueProfiler::avaliable变量. 在ValueProfiler的构造函数中将它置为1. 这
        里用到了一个隐含的知识: 优化的执行顺序是: 所有Pass的构造函数 ->
        runOnFunction. 也就是Pass都是在一开始就全部初始化好了的. 因此如果是使用
        了-insert-value-profiling, avaliable就会为True. 于是Value-Trap的作用就可以被avaliable代替了.

.. [#] 因为在写入ir的时候需要将其它类型 转换(cast) 到i32 类型.castoff则是反向过
   程,脱掉cast语句,因为cast语义是不改变值内容.所以在大部分情况下castoff过程都是
   安全的.


Q: EdgeProfiling的实现
------------------------

    A: EdgeProfiling的实现比较简单,是只使用一个大的数组作为计数器来设计的.唯一
    注意的是计数器的安排是值得考究的. 总的来说,计数器的每一个格子都定义为了一条
    边的计数. 如果当前节点的后继节点只有1个,那么当前节点到后继节点自然形成了唯
    一的一条边,其计数器安放在当前节点的末尾.如果当前节点的后继节点有多个.对每个
    后继节点进行遍历.如果后继节点是一个关键边(Critical Edge), 首先通过插入一个
    空的基本块切离边(因为实际上无论是插到当前节点还是后继节点,都不能够唯一的表
    示经过的边,所以就在边上插入一个空的节点,将计数器安放在那里,那么当经过边的时
    候和计数器增长就是等价定义的了.),然后安放计数器.如果不是关键边的话,只需要简
    单的把计数器安放在后继节点的开始即可.因为后继节点的数量等于边的数量.

    在读取的时候也是按照同样的过程重复一遍.因为遍历的顺序是一样的,所以两次访问
    到的同一个计数器单元是对应着的同一条边.当返回基本块的执行频数的时候,则需要
    将所有包含该基本块的出边和入边的权值的和加起来除以2.就是基本块的执行次数了.


Q: LoopCycle的ValueProfiling实现
---------------------------------

   #. **识别loop cycle**

      cycle也就是循环次数的那个量(抱歉表意不准),这个量的值也就是标识这循环的次
      数,其表达式是 :math:`\frac {end-start} {step}`.

      识别cycle的方法是从特殊到一般,首先通过尽可能的处理cgpop中的各种循环,一个
      一个的调试错误,从而尽可能的覆盖更多种类的循环.具体的调错过程在 *loop
      cycle analysis* 文档中. 不过比较分散,这里整合起来完整的描述一次.

      首先需要使用-O3级别的优化对代码进行优化,主要的是和循环相关的几个优化,因为
      这些优化可以简化循环的结构,从而减小分析的工作难度.

      首先分析的起点是寻找到循环的出口,实践证明逆向分析更容易一些.如果循环只有
      一个出口,那很自然的就确定下来了. 但是循环有多个出口的情况下,我们需要选定
      唯一一个用于分析的出口,我们称为真退出,因为大多数循环的设计还是for loop,是
      有一个既定的循环次数的.其它出口的情况一般都是 ``if(quit) break;`` 这类判
      断,提前结束循环的. 如果是while循环那种不定长的循环会怎么样呢?答案是那很快
      就会分析失败了. 确定真退出的方法,我们使用了一种不太稳定的断言:

         *“如果退出在回边上,那么就断定它是真退出”*
      
      目前而言是足够了.因为大部分情况真退出是和步进i++在一起的,也就是:
      ``i++;if(i==end) goto quit; else goto header`` 所以这里会涉及到回边.

      下一步是找到真退出的终止指令(最后一条指令),大部分情况下,它是一个 ``br``
      指令.我们取它的第一个参数,它是一个icmp的计算指令,通过比较返回true或false,
      从而控制跳转的方向.

         |  *“终止指令应该是一条条件比较指令”*
         |  *“条件比较指令应该是整数比较(icmp)”*
         |  *“比较方式应该是等于或者是符号大于(signed great)”*

      事实上,优化器会将各种比较情况优化成上面的等于或者符号大于,并且是条件满足
      的话转到循环退出,目前还没有遇到其它种类,要是遇到的话,就要修改断言了.所以
      是从特殊到一般的.如果是符号大于的话,那么就需要多加一个步进.例如 ``i>5 ->
      quit`` 那么实际上是在i=6的时候退出的.

         |  *“比较指令的第二个参数应该是终止变量”* 
         |  *“终止变量应该是一个循环不变量”*
         |  *“比较指令的第一个参数应该是归纳变量(Induction)或者是步进之后的归纳变量(Next)”*

      终止变量的断言比较容易理解,要是它随着循环每次都在变的话,那么我们会很为难
      的.归纳变量和步进之后的归纳变量是什么意思?实际上递增的那条指令 ``i++`` 正
      确的表达是 ``i=i+1``.而LLVM的SSA形式使得之前的表达是不合法的.正确的表达应
      该是 ``%i2=%i1+1`` %i2和%i1都是以前的i的前后两个状态,也就是对应这归纳变量
      和步进之后的归纳变量. 回到header之后,会有一个 ``%i1 = phi [%start,
      preheader] [%i2, latch]`` 又将%i2重命名为%i1. 下面就要确定出到底是
      Induction还是Next.

         *“比较指令的第一个参数只能是Load指令或者PHI指令或者Add指令”*

      首先通过上面的断言把情况限制到这三种指令中,减小分析压力.首先如果它是一个
      Add指令,那么我们就能断定:

         *“如果比较指令的第一个参数Add指令，那么它是Next”*

      这种情况下应该减小一个步进,比如 ``%i2=%i1+1,if(%i2=5) goto quit`` 当
      start=0时,%i1=4时循环就退出了.实际涉及循环体的是%i1,所以循环次数应该是
      4-0=4次,而不是5-0=5次.

      如果它是一个PHI指令,那就可以初步判断它是一个Induction了.
      
      至于实际情况,还需要判断这个PhiNode的第一个参数和第二个参数实际指向的是不
      是相等的Value,这种情况是由于循环内部立即跟了一个if造成的,循环可以选择执行
      计算复杂的一边,也可能执行计算量小的一边.于是两边的归纳变量实际上都是指向
      Header中最原始的归纳变量的两个别名.

         |  *“如果比较指令的第一个参数是Phi指令，那么它是Induction”*
         |  *“如果Induction不在Header内,并且它的两个入口指向的同一个值,认为这个值才是真的Induction”*

      找到了Next或者Induction之后,要继续把另外一个缺的找出来.方法是对Header中的
      所有PhiNode遍历,

         |  *“如果找出了Induction,并且PhiNode==Induction,那么Next等于PhiNode的从回边来的值”*
         |  *“如果找出了Next,并且PhiNode从回边来的值==Next,那么Induction=PhiNode”*

      实际上,对于Induction的情况的断言稍显得不必要,应为已经确定出了Induction,它
      的入口的某个值就是Next,这里只是形式上统一,代码上写在同一个循环内的.

      对于Start值:
      
         |  *“如果是有Predecessor,那么Induction从Predecessor来的值就一定是Start了”*
         |  *“如果没有,那么PhiNode的所有从循环外部来的值应该相等,并且是Start”*

      这个断言应该没有什么问题,比较容易理解.要是从外部来的多个值都不相等,那怎么
      知道实际是从哪里来的.有一点是不知道是不是该做castoff,目前还没有遇到需要
      castoff的情况.
      
      如果它是Load指令,也就是实际的和内存打交道,已经涉及使用到了栈或者堆空间了.
      需要的分析是简单的内存依赖分析了.Load的参数是读写的地址,我们要研究的对象
      则是这个地址(PSi),是一个指针类型. 首先,对PSi的读取操作不用管,关键是对PSi
      的写入操作,应该只有两条指令.第一条是把初始值写入,第二条是把Next值写入.

      实际上,PSi的写指令多余2条,因为会有多个循环都共用一个PSi的情况,所以一条是
      在循环前面,离循环最近的写指令,一条是在循环内部的写指令.

         |  *“如果写入的值是循环不变量,并且写指令在LoopPredecessor或者LoopPredecessor的Predecessor中,那么认为它是Start值”*
         |  *“如果写指令在循环内,并且写入的值是一个Add指令,那么认为它是Next值”*
         |  *“比较指令的第一个参数是Induction”*
         |  *“找到的Start值和Next值应该都只有一个”*

      可以看到,“离循环最近的写指令”是通过限定Predecessor和Predecessor的
      Predecessor来实现的,也就是搜索深度为2,这是一个不完全的实现.

      现在，Start,Next,End都找到了.就该找步进量(Step了).Step的断言也非常简单:

         *“Next是Add指令,第一个参数是Induction,第二个参数是常量,那么第二个参数就
         是Step了”*
      
      常量的断言是不完全实现,不过也足够了.本来该大结局了.但是有一些特殊情况是
      Next是一个PhiNode.这种情况的出现也是由于循环内有一个if判断,两个分支上都有
      Next.所以增加下面的断言:

         *“Next是PhiNode,并且对于每个入口而言,都满足上面的断言,并且第二个参数都
         相等,那么任意一个入口的第二个参数就是Step了”*

      所有的条件都找到之后,下面可以生成cycle的计算指令了.首先就是Start和End类型
      不一致的问题,需要插入cast指令,使用断言:

         *“Start的类型和End的类型都是Integer类型”*

      然后,对于 *“Start类型和End类型的长度不等的情况”* , 插入 ``start = cast
      Start to type(End)`` .最后根据公式:

      .. math::

         cycle = \frac {End-Start+OneStep*Step} {Step}

      生成计算指令.OneStep是前面提到的,多加一个步进的情况.有效的值是 [-1,1] 的
      整数.在实际代码中,为了生成紧凑的代码,还使用了一些额外的小技巧.

      最后将cycle计算指令,插入到代码的Loop的Predecessor中,如果没有Predecessor就
      插入到start值所在的BasicBlock中.如果是一个常数的话会使用``ConstantFold``
      来计算指令得到一个常数,由于常数不能直接插到代码中,所以它是临时的,需要调用
      者及时处理,要是不手动直接或间接插入这个常数的话,那么这次的运算结果就会丢失.

   #. **进行插桩**
   
      寻找loop的循环并且插装的代码在 ``loop.cpp`` 中,

      在LoopCycle中得到了cycle的Value变量,并且如果开启了
      ``-insert-value-trap`` 和 ``-insert-value-profiling`` 之后,会把那个循环变
      量进行插装. 插装地点在Preheader, 必须要在Preheader中插, 如果没有Preheader
      则创建一个. 因为Preheader能够满足一定会转入循环,其它任何地方都不能满足这
      个条件.

      由于识别的只是真退出,也是循环正常运行完成时退出的那个出口,如果循环有多个
      退出的话,可能会在其它地方提前退出.那么这个时候循环的实际执行次数就小雨我
      们插装的那个值.我们可以简单的定义我们的查找目标是上界来规避这个问题.


Q: pretty_print的实现
----------------------

pretty_print的代码在 *llvm-pred* 的 display.cpp 中,主要用于打印人类可读的
llvm::Value的表示,例如 ``i32(i64*(@global_[0][1][0]))-2-1`` 实际上是由好几条语
句完成的工作.

pretty_print被设计为可以打印任意的Value量,但是目前使用最多的还是用于打印循环次
数,其实现原理是由于llvm的SSA表达形式,例如

.. image:: graph/llvm-ssa
   :scale: 50
   :align: center

是一个ssa表达,通过递归遍历,加上符号翻译,就能够转化为 ``%1 = *@global+i32(-1)`` 的可
读形式表达式.下面是翻译时使用到的符号约定(类C语言):

+  括号: 按照C语言符号优先级打印
+  双目运算符: 按照C语言定义翻译,(对于加上一个负数,加号省略)
+  比较运算符: 按照C语言定义翻译
+  常数: 直接打印其值. 如果是全局变量, 打印'@'+变量名称, 同llvm的ir表达.
+  函数参数: 打印'%'+变量名
+  Instruction:

   -   load: 打印'*'+递归翻译,表明是读取指针内容.
   -   alloca: 打印'%'+变量名,表明可能是中间值,源代码中定位不到. 
   -   select: 打印 '(' ... ') ?' ... ':' ... ,C语言选择风格
   -   cast: 打印 '('+type+')(' ... ')' 类型,C语言强制转换风格,两边加括号是为了可读性.
   -   getelementptr: 打印 ... '[' idx1 ']' '[' ... ']' ... ,C语言数组访问风格
   -   phinode: 打印 '{'+...+'}||{'+...+'}'+... ,C语言的或风格,表明这个值可能是
       第一部分,可能是第二部分.具体是哪个部分是由运行时决定的.一种特殊情况是每
       个入口实际上都是一样的内容,此时则不必打印'||',直接打印出来即可. 
       
       实现上通过创建一个字符串流,然后递归收集每个入口的文本表达,然后使用一个
       set来过滤重复的内容,如果最后set大小为1,说明所有入口值相等,否则按照原始的
       语法打印出来.

       另外一种特殊情况是,phinode迭代展开的时候出现了无限递归,有一个phinode自身
       包含了自己. 实现上在递归的时候使用一个栈来记录访问的次序,如果某次展开
       phinode发现在stack中已经有了.则说明出现了自身引用,此时返回一个魔术字符串
       "|Delta|", 用于表明是自身引用,由于它太特殊了,所以使用希腊字母来表达. 其
       引用范围是由'#'后数字表明 '||' 的个数所匹配的表达式.例如
       :math:`\Delta:=1||\{\Delta\#1+1\}` 是一个自身引用,其表达的含义是这个值可
       能是1,可能是自身加1.因此实际上它表达了一个线性增长的序列:
       :math:`(1,2,3,...)`. :math:`\Delta:=1||\{2||\{\Delta\#2+1\}\}` 则是深度
       为2. |Delta| 还有一条运算法则,即 :math:`\Delta||X=X` 即如果|Delta| 出现
       在一个phinode中,那么它自己可以省略.明显的: :math:`\Delta:=\Delta` 是隐含
       一定成立的, 所以再写出来是没有必要的.根据这条规则,可以简化一些表达式. 实
       现上是通过在phinode的展开中比较某个入口的表达式等于 |Delta| 的话,则忽略
       这个入口. 

最后的结果,会一直逆向追溯到访问内存的语句. 有可能最后结果是常量,喜闻乐见.有可能
是全局变量,可以在源代码中定位出来的,那么我们的(循环次数)变量表达式就给出来了.还
有可能是中间变量, 还需要更加深入的分析. 或者是分析失败.

鉴于实现上的原因,pretty_print无法实现结构化简,使得生成的表达式会有很多冗余的部
分,对于出现多次的同一表达式也不能够判断其间是否发生了读写操作.例如:
``{{*%X||*%Y}||*%Y}||*%Y`` 其间出现了3次读取中间变量指针 ``%Y`` 操作, 但是并不
能简单的说这三个 ``*%Y`` 的值是一样的.因为实际上这些读取指令可能分散在多个基本
块中,中间可能夹杂有store指令改变其值. 至于这个表达式是否应该简化为 ``*%X||*%Y``
还不太清楚,从含义上是可以的.从和ir结构对应的角度上是不应该简化的.反正现在实现方
式决定了实现不了简化.就只有把这个问题先放到一边了.



Q: Resolver的实现
------------------

Resolver这个类提供了统一方便的依赖分析途径. 它是一个模板类, 也就是说可以通过模
板参数来控制到底是使用何种途径来进行依赖分析::

   Resolver<NoResolve> R
   R.resolve(Target, callback);

依赖分析分为两个部分, 一个是直接分析 *direct_solve*, 另一个是深入分析 *deep_solve*.

1.  *direct_solve* : 该分析是直接分析IR的SSA的依赖关系, 对于寄存器变量, 它们的
    数据依赖就隐含的包含在SSA形式中. 所以可以直接获得. 例如 ``%i = add i32 %a,
    i32 %b`` , 那么 ``%i`` 则直接依赖 ``%a`` 和 ``%b``.当分析到了内存访问指令的
    时候, 诸如loadInst,storeInst,callInst等, 因为此时参数是指针类型,不再是直接
    依赖问题而是内存依赖问题了就不能够再继续分析, 并将这些指令作为 ``unsolved``
    返回出来. 给下一个阶段继续分析.
2.  *deep_solve* : 该分析是用于分析内存分析指令, 输入是在上一步中没有分析出来的
    内存指令如LoadInst, 输出是对应的内存指令, 如StoreInst, 是写入内存的那条指令.
    deep_solve是一个抽象函数, 其实现又模板参数来指定. 输出的那条指令继续丢给
    direct_solve分析, 一直到不能够分析出结果为止.

direct_solve的分析的计算比较轻松, 但是deep_solve的计算则比较耗能, 所以Resolver
提供了统一的Cache. 只要一次分析, 下次查询同一条指令的时候能够直接从Cache中拿出
结果. Resolver提供三种不同的 deep_solve 实现. 分别是:

1.  *NoResolve* : 不提供有价值的依赖分析, 输入什么直接输出出去. 由于输出的被
    Resolver直接作为已经解析出来的结果. 认为它是solved了, 就会继续分析下去. 实
    际上是实现了最大化依赖(全依赖)的结果, 将内存分析指令当做普通的SSA指令分析,
    因此不会有 unsolved 指令产生. 通常作为其它分析之后的封尾之用, 将其它分析的
    unsolved指令封闭.
2.  *UseOnlyResolve* : 是使用LLVM的User和Use来进行分析, 也就是不进行别名分析.
    例如分析 Load %a, %a的Use列表则表示所有使用了%a的指令的集合::

      Store %a
      Sub %a
      Load %a <---
      Add %a
      Store %a 

    似乎在代码的位置上先于分析的指令的, 在Use列表中都在该指令之后. 因此, 我们通
    过扫描分析的指令之后的位置, 找出第一条Store语句, 就是所依赖的结果了. 但是这
    个断言并不是绝对成立的, 只是经验上似乎是如此. 所以可能会引起错误.
3.  *MDAResolve* : 使用 *MemoryDependenciesAnalysis* 框架的分析方法. 由于它的初
    始化需要显示的传递MDA进去, 所以调用上有些不同::

      Resolver<MDAResolve> R;
      R.get_impl().initial(this);
      R.resolve(...);
    
    注意, 由于MDA的分析结果并不是我们想象的那么好, 并且它的分析速度实在是一般般
    ( *O(n)*), 而且代码实现质量不太好. 所以实际上不推荐使用. 大部分情况下
    UseOnlyResolve就能够满足需求.


Q: 使用Resolver的数据
----------------------

Resolver进行一次数据分析后会返回一个 ``ResolveResult`` 的元祖数据,利用该数据能
够还原出来完整的遍历路径, 该元祖的成分比较复杂.需要特别说明一下.

第一个部分是已经解析出来的列表(resolved).每一个元素是Value*的类型. 第二个部分是
未能够解析的列表(unsolved).每个元素也是Value*类型. 第三个部分是隐式依赖映射表.
每个元素的类型是Value*->Use*的映射. 

Use是一个非常有用的结构,能够建立使用与被使用者之间的关系,它包含两个部分
:getUser---就是使用该值的指令.get---就是使用的哪个值. 例如 ``%1 = add %2, %3``
. 这里有两个Use关系:{%1,%2}, 使用者是%1, 被使用者是%2.  {%1,%3} 使用者是%1, 被
使用者是%3. 

ResolveResult结构的遍历过程就是建立DDGraph的过程. 所以可以直接使用
ResolveResult, 也可以使用DDGraph来遍历. 但是两者还是有细微的差别. 在后面会具体说道.

首先选定一个根节点,然后根据SSA进行递归. 这些递归经过的节点都已经在resolved列表
中的话就说明它是已经被解析的了. 如果遍历到的节点发现在unsolved中, 那说明已经结
束了. 该节点是没有被解析出来的. 如果在resolved列表中,并且发现它还在隐式依赖映射
表中. 说明这里不是SSA依赖类型, 例如UseOnlyResolve会给出::

   %2 = load %3 ---> {store %4, %3; %3}

这条依赖就不是SSA, 而是内存依赖分析结果分析出来的. 而NoResolve会给出::

   %2 = load %3 ---> {%3 = alloc 8; }

这个就是SSA依赖. 由于NoResolve没有进行内存依赖分析, 所以直接粗暴地给出的SSA形式.
但是比较复杂的是隐式依赖函数调用的情况. 例如在隐式映射中会有两个条目::

   %2 = load %3 ---> {call get_param(%4,%3); %3}
   %4(Argument*) ---> {store %5, %4; %5}

   define get_param( %4, %3 ) {
   ....
   store %5 %4
   }


后面的整个是一个Use. 为了能够正确的进行遍历, 需要先吧Use拿出来,发现是CallInst,
然后经过一个变换findCallInstArgument, 会找到对应的函数的参数(Argument类型). 这
个时候在映射表中, 会储存Argument真正的依赖的store指令. 实际上第二条映射关系已经
跨函数了, 是在另外一个函数中的内容!!

而在DDGraph中, 储存的关系没有Use结构, 只是Instruction. 所以不能够获取到关联的具
体参数. 实际上, 隐式依赖Call指令的情况被翻译成了多条Load指令指向1条Call指令(实
际上是不同的参数, 但是没有体现出来), 然后这条Call指令又依赖了复数的store指令(实
际上是不同的参数,但是没有体现出来). 由于这个原因. 直接使用DDGraph遍历在遍历到
Call指令的时候需要手工查询一下依赖的到底是具体的哪个参数.

Q: MDAResolve的实现
----------------------

find_dependencies过程的目标则是去寻找这部分指令的内存依赖.内部使用MDA来实现,给
定一条内存操作指令(load,store),MDA查询能够返回出一个查询结果和一条关联指令.
*Def* 表示确定存在依赖, *Clobber* 表示可能存在依赖,直译过来是冲突,表示对于找到
的指令不知道是存在依赖还是不存在,其结果基本上无法用. *NonLocal* 表示在本基本块
内找不到结果.  *NonFuncLocal* 表示在本函数内找不到结果. 前两者附带了一条所依赖
的指令, 后两者则不提供.

一条指令可能会和多条语句冲突,只和1条直接依赖.所以find_dependencies使用迭代的方
式进行多次查询:先使用MDA的getPointerDependencyFrom可以寻找一个基本块内的依赖,如
果找到的是Def则直接返回,如果找到的是Clobber则继续扫描,直到该基本块完全扫描完,返
回NonLocal,然后MDA提供一个getNonLocalPointerDependency的方法可以在其他基本块中
继续查询依赖,返回的结果还额外包括一个BasicBlock*,该结果只是在其它基本块中依赖的
第一条,还需要使用getPointerDependencyFrom继续扫描完该基本块剩下的依赖.通过这样
迭代进行,则能够成功的找出那条Def依赖,并且是store指令,于是我们成功的完成了内存依
赖分析,找出了写该指针的时候的指令.因此指针的内容就自然而然的知道了.或者会找到
NonFuncLocal,表明该指针实际上是依赖函数的参数的.这种情况下就需要找到调用该函数
的所有call指令,调用的时候传入的实参则是依赖的内容.

对于全局变量,虽然也可以向上面一样处理,但是全局变量存值的指令可能会和实际分析的
指令离得很远,而且大部分情况下都是属于NonFuncLocal的.所以我们直接使用全局变量的
use列表(储存了所有使用该值的指令),也就是不再进行别名分析了.从该列表中找出store
指令,则是写入全局变量时候的指令.但是如果找出两条以上的store指令则要格外小心了.
需要使用callgraph找出离分析的指令更近的store.

Q: MarkPreserve的实现
-----------------------

MarkPreserve的作用是对代码进行标记, 使用LLVM的Metadata, 虽然标记之后想怎么做都
行, 但是本来是设计为标记的为保留的, 所以名字中含有Preserve. 提供标记单条指令的
``mark`` 和递归标记所有依赖的 ``mark_all``. mark_all 也是一个模板函数, 可以使用
Resolver的所有方法: ``mark_all<NoResolve>(V)`` 

Q: LoopCycleSimplify的作用
----------------------------

LoopCycleSimplify只是一个Wrapper的类, 实际上它做的事情就是那些对LoopCycle进行的
所有的如内存依赖分析, 插桩, 标记等等的工作. 因为LoopCycle 过程用于找出循环次数
变量, 为了保持它的实现的干净纯洁, 它只分析不做事情. 因此做事情的脏活就只能够统
统丢给LoopCycleSimplify来完成了. 总的说来, 它干的事情是: 找出循环次数, 然后使用
Resolver分析循环依赖, 并递归的把所有的依赖都进行标记.

Q: Slash & Shrink 与 minicore
-------------------------------

minicore(小核), 是一个常见的概念. 虽然其它很多地方都在使用这个名字, 但是这里我
们独创(wish)的将它引入进来作为我们分析的一种实现思路. 其思想十分简单, 就是对于
分析出来的循环次数指令连同它的所有依赖进行标记. 然后再把其它所有代码都删除, 这
样就能够生成一个小核. 理论上这个小核的运行速度会非常的快. 并且它在我们标记的指
令上的表现是与原始程序是一致的. 因为我们将它的所有依赖都标记了. 然后我们还能够
在小核上进行ValueProfiling, 就能够把所有的循环次数都拿出来. 该次数和原始程序的
次数是一致的. 因此我们使用该次数再乘以原始程序的循环内的指令数, 就能够进行时间
估算了.

小核无疑是使用方便的, 因为它的表现和原始程序一样, 我们怎么调用原始程序的, 保留
同样的输入文件, 同样的运行时参数, 调用小核, 就能够获得循环的次数. 无疑是非常的
具有吸引力的.

基于该思想, SlashShrink 过程就是切削代码生成小核的过程. Slash和Shrink两个词都是
切,削的含义. 所以这里加强了语义. 基本上它的工作有以下重点:

1.  标记call指令, 如果检查到某条call指令调用的函数是程序内定义的函数, 那么这个
    call指令是整个callgraph的一个节点, 十分的重要, 所以我们标记它, 就能尽量保持
    callgraph不变.
2.  验证标记是否封闭, 也就是说不能够一条指令标记了, 但是它的依赖没有标记. 这样
    切削过后就切坏了. 这个是对所有的已经标记的再使用 ``mark_all<NoResolve>`` 再
    进行补充标记, 因为NoResolve是封闭的, 所以能够实现我们要的效果.
3.  进行切削, 当需要删除某条指令的时候, 首先把它的操作数置空, 解除引用. 然后就
    可以删除了.
4.  保留main函数, 因为main函数中有很多初始化代码, 并且不容易识别, 所以我们整个
    保留. 事实上这个是人工的结果, 要是能够让机器决定是否保留自动化程度就更高了.

并且SlashShrink还通过不同的 *切削工艺* 能够控制小核的大小,在不破坏结果的前提下
缩减小核, 就能够进一步的加快执行速度.  它正是通过环境变量 ``SHRINK_LEVEL`` 来实
现的:

1.  ``SHRINK_LEVEL=0`` : 表示不切削, 保留所有指令, 这样我们可以看到哪些指令标记
    了, 方便的检查错误.
2.  ``SHRINK_LEVEL=1`` : 保留所有的cfg, 进行切削. 这是一个稳重的做法. 保留cfg就
    是保留整个程序的结构不变, 这个是通过标记每个基本块的转移指令及其依赖来实现
    的.
3.  未来, 还有保留整个callgraph, 等等不同的,更加细致的等级分类.
4.  未来还能够不标记那些常数的循环次数等, 因为它们能够静态分析出来.
5.  未来还能够不标记循环次数的那条指令, 而是标记它们的哪些unsolved的指令, 然后
    剩下的计算再推倒出来. 此时minicore有一个更加合适的名字: loader, 表示它是一
    个引导, 只获取了前面部分静态分析不了的代码. 可以说loader是我们的最终目标.
6.  未来还能够不标记那些循环次数比较小,影响比较小的循环. 也就是变成一种近似结果
    . 至于这个是否有必要可以再作商议.

Q: 数据依赖图
--------------

数据依赖图( *DDGraph* )的一些数据组织在 [使用Resolver的数据] 一节中有描述. 它的
实现主要是两个LLVM的模板类:GraphTraits和DOTGraphTraits. Traits是C++模板编程中的
一个概念,如果不理解Traints的出发点的话,比较难理解为什么LLVM会这样设计. 简单说来
就是利用模板的特化性质, 能够提供特定的类的一些属性. 例如GraphTraits的Function特
化 ``GraphTraits<Function*>`` 定义了child_begin和child_end两个迭代器范围函数是
Function的BasicBlock的begin和end. 也就是说它表明了Function这个类如果是看做一个
图的话,它的子节点就是它里面的基本块. 我们定义好了GraphTraits的特化, 我们就定义
好了一个图. 然后LLVM会统一的对待这些图, 并把它们绘制出来.

DOTGraphTraits也是同样的, 但是它的目的是提供把这个图, 转化成dot文件的时候所需要
的细节. 例如图的名称, 节点的文字样式, 边的文字样式, 等等细节. 通过它, 我们能够
掌控输出的dot的每个细节.

Q: DDGraph::expr()
---------------------

这个是用于生成线性的数据依赖表达式, 和pretty_print的目的是一致的. 但是不同的是,
pretty_print是基于递归地输出流(ostream)的直接翻译, 如果需要进行一些修改, 十分的
麻烦. 在它基础上实现的括号系统,简直复杂得要死,十分难以调教.不利于以后的深入发展
.在制定pretty_print的时候就已经规划好了基于结构化翻译的expr.现在这里正是它的实
现. pretty_print作为轻量级的表达式输出, 使用的是类似NoResolve的规则. 实际上表达
不太准确. 看看就行.

正如上所述, expr()是结构化的表达式翻译, 它先从根节点开始转化成文字, 然后向上直
到到达根节点. 父节点能够取得所有子节点的对应的表达式, 然后再组合成自己的表达式.
在这个过程中, 父节点能够修改子节点的表达式. 并且影响到所有相关的节点. 由于
DDGraph完全的具有这样的结构, 所以在其基础上实现expr是十分合理的选择.

由于DDGraph是使用Resolver制作出来的,Resolver在创建的时候能够指定何种解析规则.
所以expr()能够完全实现pretty_print的功能, 还能够提供很多自由方便的能力.

例如expr提供引用的能力, 也就是如果一个节点被三个以上的父节点所引用, 那么可以用
一个代号( ``#?`` )来表达它, 这样就可以避免重复啰嗦的表达式将实际的核心所掩盖了. 

但是expr()的实现使用了LLVM的Twine. 一方面提高了性能, 减少了字符串函数的使用的频
率. 另一方面使得代码十分的复杂, 不宜阅读. Twine的一大特点就是它本身并不保持内存
, 只是指向一个外部的内存. 所以很多地方如果表达式太复杂. 需要先将它转化为字符串
放到expr_buf中, 然后再用Twine指向它. 另外Twine只能表达两个字符串相连的概念. 如
果是三个字符串相连就必须使用复数的Twine, 或者直接固化为string. Twine的优势在于
它是延迟计算. 这样延迟下来, 总能减少几次十分消耗内存和CPU的字符串连接运算, 特别
是在每个节点都需要多次连接的情况下.

工具篇
=======

Q: 如何获取opt -Ox 实际上执行的详细优化条目？
-----------------------------------------------

    A: 使用 ``-debug--debug-pass=Arguments`` 参数，如: ``opt
    -debug-pass=Arguments -O3 bt.A.bc -o bt.A.opt3.bc`` [url__]

    __ http://stackoverflow.com/questions/7656156/which-optimization-does-llvm-perform 

Q: opt -O3 执行了哪些优化？
----------------------------

    A: 
        -  Pass Arguments:  -datalayout -notti -basictti -x86tti -no-aa -tbaa
           -targetlibinfo -basicaa -preverify -domtree -verify -simplifycfg
           -domtree -sroa -early-cse -lower-expect
        -  Pass Arguments:  -targetlibinfo -datalayout -notti -basictti -x86tti
           -no-aa -tbaa -basicaa -globalopt -ipsccp -deadargelim -instcombine
           -simplifycfg -basiccg -prune-eh -inline-cost -inline -functionattrs
           -argpromotion -sroa -domtree -early-cse -lazy-value-info
           -jump-threading -correlated-propagation -simplifycfg -instcombine
           -tailcallelim -simplifycfg -reassociate -domtree -loops
           -loop-simplify -lcssa -loop-rotate -licm -lcssa -loop-unswitch
           -instcombine -scalar-evolution -loop-simplify -lcssa -indvars
           -loop-idiom -loop-deletion -loop-unroll -memdep -gvn -memdep
           -memcpyopt -sccp -instcombine -lazy-value-info -jump-threading
           -correlated-propagation -domtree -memdep -dse -loops
           -scalar-evolution -slp-vectorizer -adce -simplifycfg -instcombine
           -barrier -domtree -loops -loop-simplify -lcssa -scalar-evolution
           -loop-simplify -lcssa -loop-vectorize -instcombine -simplifycfg
           -strip-dead-prototypes -globaldce -constmerge -preverify -domtree
           -verify

Q: 如何在O3优化时关闭loop-vectorize优化
------------------------------------------

    A: 现阶段还不能很好的分析loop-vectorize,所以在优化的时候关闭它是一个很好的
    选择,只需要使用::

        opt -O3 -disable-loop-vectorization source.bc -o output.bc

    即可

Q: 如何查看支持的后端( *backend* )?
--------------------------------------

    A: 使用 ``llvm-config --targets-buil`` 查看即可

Q: 如何进行简单的pass执行顺序的输出？
--------------------------------------

   A: opt 的 ``-debug-pass`` 有这样的功能,如 ``opt -scev-aa -basicaa
   -libcall-aa -print-memdeps -debug-pass=Structure -disable-output
   bt.A.opt3.bc`` . 其中disable-output能够禁止写入优化后的bitcode文件,最后的输
   入格式如下::

      Pass Arguments:  -targetlibinfo -datalayout -notti -basictti -x86tti
         -no-aa -basicaa -domtree -loops -scalar-evolution -scev-aa -libcall-aa
         -memdep -print-memdeps -preverify -verify
      Target Library Information
      Data Layout
      No target information
      Target independent code generator's TTI
      X86 Target Transform Info
      No Alias Analysis (always returns 'may' alias)
      Basic Alias Analysis (stateless AA impl)
        ModulePass Manager
          FunctionPass Manager
            Dominator Tree Construction
            Natural Loop Information
            Scalar Evolution Analysis
            ScalarEvolution-based Alias Analysis
            LibCall Alias Analysis
            Memory Dependence Analysis
            Print MemDeps of function
            Preliminary module verification
            Module Verifier

   可以看出print memdeps的计算是在两个aa分析之后才完成的,因此能够使用两个aa的分
   析结果.

.. _`using-profiling`:

Q: 如何在 LLVM 3.4 版本中使用 profiling 功能?
-----------------------------------------------

    A: 由于一些原因,LLVM在3.4版本中完全移除了对profiling功能的支持,认为这个
    profiling功能有缺陷,在想新的架构但是还没有想出来. 但是对于做项目的我们总不
    能等着它不知道什么时候才能拿出新架构出来.为此我们只能通过一些额外途径把这个
    功能补回来.(当然,降级也是一个可用手段).

    *  在 `github`__ 下载从LLVM 3.3 版本中抽取出来的profiling库,根据README中的
       说明安装.
    *  默认会安装到 */usr/local/lib/libLLVMProfiling.so* 路径中,该库具有插桩和
       读取生成数据的能力. 使用::

          opt -load libLLVMProfiling.so -insert-edge-profiling input.bc -o output.bc

       来完成插桩. 同时可以使用 ``opt -load libLLVMProfiling.so -help`` 来查看
       所有(额外)支持的功能.
    *  其它的则和LLVM 3.3 的使用没有区别.

__  https://github.com/xiehuc/llvm-prof

Q: 如何手工将插桩后的bitcode编译为可执行文件?
-----------------------------------------------

    A:大概思路是 .bc |srarr| .o |srarr| elf 其中第二步是关键.因为我们需要用原来
    的编译器去正确且自动的链接最根本的那些库,比如说libstdc++等等,而那些编译器明
    显不支持bitcode,只支持obj格式的.所以我们需要使用::

        llc -filetype=obj input.bc -o output.o

    转化为obj格式,之后再用gfortran,gcc,g++或者是clang,clang++去链接非常基础的库
    .如果是使用了MPI,则需要用mpicc去链接mpi的库,并且还有一些是依赖的外部库,看以
    前编译的是怎么编译的.需要在makefile中开启显式输出命令功能(就是使用的命令显
    式输出出来,该命令前面加上@符号),不过bt.A不需要就不管了.

    最后是profiling使用的profile_rt库.全部链接好就能正确编译了.例如::

        gfortran bt.A.o -lprofile_rt -o bt.A
        mpif90 cgpop_db.o -lprofile_rt -lnetcdff -o cgpop_db


Q: 如何正确的使用LLVM的edge profiling?
----------------------------------------

    A: 虽然llvm-prof工具的edge profiling使用起来非常简单,但是还是有一些 **陷阱** 
    十分值得注意!!

    插桩过程如同一般的理解一样,使用 `动态加载libLLVMProfiling.so
    <using-profiling_>`_ 的方法插桩即可.

    但是在使用 ``llvm-prof`` 读取的时候,第一个参数是bitcode文件,要使用 :red:`插
    桩前` 的bitcode.考虑到edge profiling是使用顺序来建立index和计数器之间的关系
    的. 所以插桩和读取两次访问需要使用相同的输入bitcode

    不过ValueProfiling是使用 :red:`插桩后` 的bitcode.

Q: 如何列出profiling所有basicblock的执行频数?
----------------------------------------------

    A: 使用github提供的llvm-prof ``llvm-prof -list-all bitcode.bc prof.out``

Q: 如何打印出value profiling的具体内容?
-----------------------------------------

    A: 使用github提供的llvm-prof ``llvm-prof -value-content bitcode.bc
    prof.out``. 需要注意的是,不加入 ``-value-content`` 打印出来的是report模式.
    Value Profile部分是经过排序后的输出,第一列是捕获时设置的id, 加入
    ``-value-content`` 打印出来的是具体的内容,是没有经过排序的,第几行就表明了id
    是多少,这样的设计是因为report模式主要是给人看的,后者是为了进一步方便程序处
    理的.

Q: 如何绘制value profiling值变化曲线?
---------------------------------------

    A: 在源码的scripts目录下提供了一个 ``drawline.py`` 的脚本,直接使用
    ``./drawline.py value.log outdir`` 即可在 *outdir* 目录下生成所有值的变化曲
    线.value.log 是在上一个问题中用 ``-value-content`` 生成出来的文件.

Q: LLVM支持的所有Analysis的作用?
----------------------------------

   A: 首先,LLVM具有Analysis和Transform两种, 一个是获取各种分析信息,并不改变代码
   结构. 一种是执行某个具体变换,用于优化.它们可能都是Pass,FunctionPass之类的.就
   两种来说哪个对于编程更重要,应该是前者. 因为后者提供的头文件更少. 很多情况下
   都只是cpp文件. 并且opt -O3 优化实际上已经执行了大部分Transform了. 所以不需要
   直接的调用. 而Analysis则相反. 很多情况下使用LLVM的Analysis都有助于我们完成我
   们的需求.

   截至 3.4 版本的Analysis有如下几种 [#analysis]_ , 下面的主要内容来自 llvm 官方文档的翻译.


   +   :redi:`AliasAnalysis` [#alias]_ : *别名分析* (又称指针分析) 是一类尝试决定两个
       指针是否指向同一个内存对象的技术. 别名分析的实现有许多不同的算法, 有不同
       的分类方式: [#alias-classify]_ :
       
       -   是否与控制流相关: flow-sensitive and flow-insensitive
       -   是否与上下文相关: context-sensitive and context-insensitive
       -   是否与特定领域相关: field-sensitive and field-insensitive
       -   实现方式分类: unification-based and subset-based

       在进行别名分析时，需要提出查询是 Must, May 还是 No alias才能得到结果,表
       明两个指针是一直指向同一个对象,还是可能指向同一个对象,还是绝不会指向同一
       个对象。由于判定任意变量在运行时是否真的相关的问题，是一个不可判定问题，
       它等价于图灵机停机问题，所以编译人员无论是对程序进行静态还是动态别名分析
       ，总是存在无法确定的情况。

       *AliasAnalysis* 类是一个基础的抽象接口,用于程序和LLVM系统的别名分析实现. 被
       设计为支持广泛的实现方式和程序(但假设现在程序只是flow-insensitive的).

   .. [#analysis] http://llvm.org/docs/Passes.html
   .. [#alias] http://llvm.org/docs/AliasAnalysis.html
   .. [#alias-classify] http://blog.csdn.net/slowboy2008/article/details/2737580

   +   *AliasSetTracker* : 许多Transform需要一组别名是否在某个作用域内有效的信
       息,而不是两个指针是否(成对)满足别名. 因此该类用于有效的从成对的别名分析
       结果中计算出别名集合的信息.
   +   *BlockFrequencyInfo* : 用于估算ir基本块的频率 
   +   *BranchProbabilityInfo* : 用于估算分支概率, 提供函数的CFG中每 *边* 的相
       对概率, 边由前趋基本块和后继索引定义(PredBlock and index in the
       successors). 从一个Block出发的边的概率总是相对于从该Block出发的边的概率.
       从一个Block出发的所有边的概率和严格等于1(100%). 我们可能有从源到目的的多
       条边, 所以我们使用一个pair (PredBlock和后继的索引)来唯一的区分一条边. 例
       如: 我们可以使用一个0到10的值来切换选择边.
   +   *CallGraph* : 该接口用于建立和操作call graph, 对于过程间优化十分有用.
       
       每个函数被表示为 callgraph 的一个节点. callgraph 节点保持追踪了哪个函数
       调用了哪个函数的关系. 一个call graph可能包含了没有对应函数的空节点. 这些
       '外部'节点用于表达控制流不能表达(或不可分析). 例如:

       1.  所有的非内连接(internal linkage)的函数都有来自一个外部节点的边. 表示
           他们可能在模块外被调用
       2.  所有函数的地址被用于非直接调用(例如先储存到内存再调用)也会有个外部节
           点.表明他们不知道什么时候会被不知道什么东西调用.
       
       在调用离开模块的时候也可能加入从函数到外部节点的出边,如果:

       3.  函数是外部的(external) 反映了他们可能调用非内连接的任何东西或是地址.
       4.  函数有一个非直接调用

       为了扩展性,可能会加入多个外部节点.当以后能够证明这些非直接调用只是和某几
       个特定的函数关联,再填入信息. 因此其结果是一个上界

       callgraph还尝试支持调用的根节点.可能是查找名为main的函数.要是找不到,就用
       外部节点作为入口节点.表明任何非内连接函数都可能被调用(常见于库函数)

   +   *CallGraphSCCPass* : 提供自底向上遍历callgraph的方式.因为callgraph中可能
       会有回路.  
   +   *CaptureTracking* : 检查指针是否可能被闭包函数捕获,该过程十分的expensive
       ,所以考虑缓存其结果. 鉴于c/c++ 98 都不提供函数闭包这么高级的主题,所以可
       以不用深入了.
   +   *CFG* : 提供一些和CFG相关的分析过程. 
   +   *CodeMetrics* : 提供一些测量代码权重(weight)的方法,用于决定是否需要内联
       (inline)
   +   *ConstantFolding* : 提供一些把操作数都是常数的指令折叠为常数的方法(编译
       时常数运算).例如 "sub i32 1, 0" -> "1". 也用于补充基本的VMCore常数表达式
       简化,这里提供一些额外的使用DataLayout信息的折叠方法
   +   *ConstantsScanner* : 提供遍历函数访问的所有常数的迭代器,用于BitCode
       writer来建立常数池(相同常数只存1份).
   +   *DependenceAnalysis* : *依赖分析* ,一看名字就很高大上. 
       用于分析内存访问间的依赖. 现在使用::

           Practical Dependence Testing
           Goff, Kennedy, Tseng
           PLDI 1991
       
       作为实现依据. There's a single entry point that analyzes the dependence
       between a pair of memory references in a function, 没有依赖返回NULL,或者
       一个 more-or-less detailed 描述.

       该Pass用于支持 *DependenceGraph* Pass. 有两个不同的Pass因为有一些有用的
       概念定义有区别. 一个依赖存在如果满足两个条件:

       1)  两个指令引用相同的内存地址,并且
       2)  有从一条指令到另外一条的控制流.

       DependenceAnalysis 着重第一个条件; DependenceGraph 着重后一个(目前还没有
       实现完)

       请注意, 这个工作正在进行,接口可能会变动. 可能的变动: 返回一个更精确的依
       赖集合而不是一个简单的描述.

   +   *DominanceFrontier* : 考虑被废弃,所以不要用.
   +   *DominatorInternals* : 该Pass为流图构建即时的dominator信息,使用下面的算
       法::

         A Fast Algorithm for Finding Dominators in a Flowgraph
         I. Lengauer & R. Tarjan, ACM TOPLAS July 1979, pgs 121-141.

       该方法实现了 :math:`O(n \log(n))` 版本的 EVAL 和 LINK, 因为它证明出了理
       论上更慢的 :math:`O(n \log(n))` 实现实际上要快于 似线性 :math:`O(n \cdot
       \alpha(n))` 实现.即使对于大型的CFG.
   +   *Dominators* : 提供 DominatorTree 的数据结构,和快速高效的 *支配* 查询.
   +   *FindUsedTypes* : 用于找出一个程序中使用到了的所有的类型.
   +   *InlineCost* : 提供启发式的内联决策 
   +   :redi:`InstructionSimplify` : 提供折叠指令的途径.不要求创建新指令. 可以进行常
       数折叠 ``("add i32 1, 1" -> "2")`` 也可以对非常数折叠,返回常数 ``("and
       i32 %x, 0" -> "0")`` 或者是某个存在的Value ``("and i32 %x, %x" ->
       "%x")`` .    
   +   *Interval* : 直觉上看, 一个 *interval* (以下简称 *区间* )是一个(可能没有
       出口)循环,它的“尾巴”后面是一个非循环节点. 表示一组CFG节点也即一个 *区间划
       分* (Interval Partition) 的一部分. 形式定义为一组节点满足除了Header的所
       有的前趋都在本区间内.  区间具有一些有趣有用的性质, 比如: 区间的头节点支
       配了整个区间.
   +   *IntervalIterator*  : 定义了一种迭代器,以深度优先的顺序来遍历CFG并返回区
       间对象. 迭代器是偏特化的,支持迭代一下几种图:

       1.  一个Function*指针,有BasicBlock节点组成. 
       2.  一个IntervalPartition& 对象引用,由区间节点组成.

   +   *IntervalPartition* : 表达一个函数的区间划分. 划分将函数的CFG分成最大量
       的区间集合. 通常用于简化CFG到单节点的区间划分(除非他是不可简化的), 
   +   *IVUsers* : (*InductionVariableUsers*)表示一些"有趣的"使用循环归纳变量的
       表达式. 也就是会跟踪一些使用了归纳变量的Value.
   +   *LazyValueInfo* : 定义了值约束的 *懒惰求值* 信息.它的目的是要最小化计算
       机要做的工作。除可以得到性能的提升外，惰性计算的最重要的好处是它可以构造
       一个无限的数据类型。 [#]_

       .. [#] http://zh.wikipedia.org/wiki/%E6%83%B0%E6%80%A7%E6%B1%82%E5%80%BC

   +   *LibCallAliasAnalysis* : 顾名思义,就是对于库函数调用的别名分析. 
   +   *LibCallSemantics* :  定义用于描述特定语言的运行时库到LLVM优化器的接口..
   +   *Lint* : lint [#]_ 是一种工具程序的名称，它用来标记源代码中，某些可疑的
       、不具结构性（可能造成bug）的段落。定义了用于系统输入的 *完整性检查*
       (*sanity check* [#]_) 的接口. 同时检查变换是否导致了一些破坏. 对比
       Verifier, Lint检查未定义行为或者无意识行为导致的构造

       .. [#] http://zh.wikipedia.org/wiki/Lint
       .. [#] http://www.ichacha.net/sanity%20check.html

   +   :redi:`Loads` : 提供简单的load指令的本地分析. 
   +   :redi:`LoopInfo` : 提供Loop类型定义.
   +   *LoopIterator* : 定义了访问一个loop内的基本块的迭代器. 现迭代器也会访问
       子循环. 但是残念的是还没有有效的方式在遍历时判断循环的出口是否会导致跳过
       子循环. 这个类本来是设计为能够工作于异常形态(*ill-form*)的循环(回边被删
       除了). 仅有的前提条件是在之前用LoopInfo分析出来的循环内的所有基本块能从
       Header访问到.
   +   *LoopPass* : 定义LoopPass,用于以Loop为单位的的Pass
   +   *MemoryBuiltins* : 提供识别内建申请释放内存的函数(malloc,free)的方法
   +   :redi:`MemoryDependenceAnalysis` : 该分析决定,对于一个给定的内存操作,它
       依赖的之前的内存操作是什么. 它在别名分析信息的基础上构建,尝试提供懒惰的,
       缓存的接口用于一些常见种类的别名信息查询.

       返回的依赖信息则有点不同寻常. 但是是高效实用的. 如果查询一个store或call
       指令,可能修改内存. 分析会返回可能从此处读取的load指令或写入此处的store指
       令. 如果查询load或call不会改变内存的, 分析会返回可能修改指针的call和
       store指令. 但是一般不会返回load指令,除非 a) 它们是不稳定的. 或者 b) 他们
       从一个确定别名(*must-aliased*)的指针读取. 返回确定别名的指针依赖而不是所
       有互相影响的指针.

   +   *PHITransAddr* : 一个追踪和处理 |phi| 时候的地址值的翻译. 当我们通过前趋
       遍历CFG时, 我们需要保证我们跟踪的地址是即时更新的.例如,人哦过我们正在分
       析一个 ``&A[i]`` 的地址然后迭代到 ``i`` 的定义,是一个PHI节点,我们 
       **必须** |phi| 翻译i来得到 ``&A[j]`` 或者其它什么的前趋节点中正确的指针

       类设计为相对小的在栈区的对象,可以复制.

   +   *PostDominators* : 后向支配树, 是支配树的反方向构建的.
   +   *PtrUseVisitor* : 提供一系列的 *visitor* (设计模式 [#]_ ),用于遍历一个指
       针的使用者(Instruction)的时候, visitor 使用基于模板的灵活的实现策略来作
       为InstVisitor提供了相似的基本行为

       例如,可以被用于快速分析alloca,全局变量或者函数参数的使用者.

       .. [#] http://zh.wikipedia.org/wiki/%E8%AE%BF%E9%97%AE%E8%80%85%E6%A8%A1%E5%BC%8F

   +   *RegionInfo* : 计算一个程序的结构树生成一个入口一个出口的区域. 基本思想
       来自 ``The Program Structure Tree - Richard Johnson, David Pearson,
       Keshav Pingali - 1994`` , 然而更详细的思想来自 ``The Refined Process
       Structure Tree - Jussi Vanhatalo, Hagen Voelyer, Jana Koehler - 2009`` .
       然而计算这些数据结构的算法完全不同.
   +   *RegionIterator* : 用来遍历区域结构的迭代器 
   +   *RegionPass* : 基于区域的Pass 
   +   :redi:`ScalarEvolution` : 用于分析和分类循环中的标量表达式. 它专门识别一般的归
       纳变量,用抽象透明的SCEV类来表示. 通过分析, trip 循环的总数和其他重要的可
       获取的性质. 这个分析对于归纳变量的替换和强度减弱十分有用.
   +   *ScalarEvolutionExpander* : 用于从标量表达式生成代码. 
   +   *ScalarEvolutionExpression* : 用于表达和构建标量表达式. 
   +   *ScalarEvolutionNormalization* : 用于规范 'post-incremented' 标量演化表
       达式. 下面的例子展示了如何规范表达式::

         for (i=0; i!=n; ++i) {
           ...
         }
         use(i);

       当在loop内部中使用的i是 {0,+,1}<%L>, 在循环外面使用的i是 {1,+,1}<%L>, 因
       为i是在循环体结束后还加了一次. 这个很不方便, 因为它表示我们需要使用两个
       不同的归纳变量. 一个从0开始,一个从1开始. 我们更愿意吧这两个看成一个统一
       的归纳变量. 在循环内部使用 *pre-incremented* 值,在循环之后使用
       *post-incremented* 值.
   +   *SparsePropagation* : 实现了一个抽象的 *稀疏有条件传播* (*Sparse Conditional
       Propagation*) 算法. 从 SCCP(*Sparse Conditoinal Constant Propagation*
       [#]_ ) 中拿过来的模型,但是提供了一个自定义的 *格* (*lattice*) 函数.

       .. [#] http://zh.wikipedia.org/wiki/%E7%A8%80%E7%96%8F%E6%9C%89%E6%A2%9D%E4%BB%B6%E7%9A%84%E5%B8%B8%E6%95%B8%E5%82%B3%E6%92%AD

   +   :redi:`TargetTransformInfo` : 该Pass暴露了代码生成信息给IR-level的Pass. 每个使
       用代码生成信息的变换被分为三个部分:

       1.  IR-level分析Pass
       2.  提供所需信息的IR-level变换接口.
       3.  使用和机器平台相关的钩子的代码生成阶段的实现

       本类提供了#2,也就是查询代码生成的IR-level变换的接口.

   +   *Trace* : 本类表示一个LLVM基本块的single trace. 一个trace是一个单入口,多
       出口,执行频率比较高(hot)的代码区域. 基于Trace的优化基本上把Trace看作一个大的,
       特殊的基本块: 因为trace路径被认为是执行频率高的.  optimizations for the
       fall-through path are made at the expense of the non-fall-through paths.
   +   *ValueTracking* : 提供帮助分析一系列计算的属性
   +   *Verifier* : 定义了函数验证接口. 可以用于一些完整性检查, 然后检查变换是
       否破坏了什么. 注意这个不提供全面的 java 风格的安全和验证, 它只是检查代码
       是良好的形式.

Q: 为何opt使用MemoryDependenceAnalysis的输出结果那么糟糕?
----------------------------------------------------------

   A: 首先,MemoryDependenceAnalysis依赖AliasAnalysis,后者是一个AnalysisGroup,意
   味着它是一个 *抽象* 的,默认是使用BasicAliasAnalysis来分析,但是AA可以叠加,从
   而改善结果. 如: ``opt -analyze -basicaa -scev-aa -libcall-aa -print-memdeps``

   其次,分析过程中可能会出现很多 ``Clobber from call`` 的结果,由于 Memory
   Dependence Analysis 分析过程中遇到了函数,但是不知道函数的具体细节.导致它只能
   假设MayAlias,也就是野指针,然后分析就返回可能冲突. libcall-aa 正式提供一些库
   函数的信息的 AA. 不过在opt中加入了 ``-libcall-aa`` 也没有什么效果,因为
   LibCallAliasAnalysis中使用了LibCallInfo来提供具体的信息(数组),但是直接使用参
   数会使用默认的构造函数,也就是LibCallInfo* LCI = 0, 也就是说llvm提供了这个框
   架,但是没有提供填充的内容. 需要我们自己去填写. 

   最后就是 ``-print-memdeps`` 作为一个简单的打印结果的测试的类,有些地方逻辑写
   得并不是太好. 比如用Memory Dependence Analysis分析出来了Clobber之后,它就结束
   了,然后打印结果字符串.但是一般而言我们自己实现的话还可以继续分析,采用一种激
   进的方式来尝试获取更有意义但可能错误的结果.另外返回NonLocal之后它就打印
   ``Unknow`` 但是我们会还想继续分析前趋基本块.

编译篇
=======

Q: 如何编译cgpop的bitcode?
----------------------------

    A: 以mpi1s1D为例,做以下的修改:

    #.  <GNUmakefile>  OPTIMIZE 改为 no --- 编译debug版的cgpop 
    #.  <linux.gnu>    77 行改为 ``FFLAGS = $(FBASE) -O0 -g -fcray-pointer`` 禁
        用优化(使用llvm自己的优化)
    #.  <linux.gnu>    FBASE 改为 ``$(ABI) $(NETCDFINC) -I$(ObjDepDir) -g -S
        -fplugin=<path of dragonegg.so> -fplugin-arg-dragonegg-emit-ir``
    #.  <linux.gnu>    ``%.o: %.f90`` 规则下的 ``@$(FC) $(FFLAGS) -c $<`` 追加
        ``-o $@`` 这是为了导出llvm的ir文件(后缀为o,伪装一下)
    #.  <GNUmakefile> ``$(TARGETX): $(OBJS)`` 一段改为::

            $(TARGETX): $(OBJS)
            	@echo "  GNUmakefile is making target '$(TARGETX)'"
            	@llvm-link $(OBJS) -o $@.bc
            	@llc -filetype=obj $@.bc -o $@.o
            	@$(LD) -o $(TARGETX) $(LDFLAGS) $@.o $(LDLIBS) 

        这里是先用llvm-link把所有的.o合并为一个bc文件,因为.o实际上是纯文本的ir
        格式,所以没有问题,然后为了交给连接器,将bc编译为.o格式(现在是真正的obj内
        容了),最后交给链接器链接为可执行文件.

Q: 如何编译NPB的bitcode?
--------------------------

    A: 以bt.A为例,做以下的修改,因为NPB混编了fortran和c,导致了修改比较复杂:

    #.  cp config/make.def.template config/make.def # 复制一份makefile
    #.  <config/make.def> F77 = f90 , CC = clang  #gfortran的最新版本没有f77程序了.
    #.  <config/make.def> ::

            CFLAGS = -g -O0 -emit-llvm 
            FFLAG  = -g -O0 -S -fplugin=<path to dragonegg.so> -fplugin-arg-dragonegg-emit-ir

    #.  <BT/Makefile> 的 .f.o 规则改为 ``${FCOMPILE} $< -o $@``
    #.  <sys/make.common> 所有的.f都加上 ``-o $@``
    #.  <BT/Makefile> 的 exec 规则::

            exec: $(OBJS)
            	llvm-link $(OBJS) -o ${PROGRAM}.bc
            	llc -filetype=obj ${PROGRAM}.bc -o ${PROGRAM}.o
            	${FLINK} ${FLINKFLAGS} -o ${PROGRAM} ${PROGRAM}.o ${F_LIB}

定义篇
=======

Q: MPI 操作原语定义
---------------------

mpi 原语是指的IR层的mpi函数, 其定义比语言级别的MPI函数要更加低级一些. 这里是
fortran的opemmpi的原语 [#]_ .

.. [#] http://www.mpich.org/static/docs/v3.1/www3/

1.  ``mpi_init_(i32* err)`` : 初始化mpi环境, *从此处开始分离出进程?* . fortran
    版本的只返回一个错误号.
2.  ``mpi_finalize_(i32* err)`` : 释放mpi环境.
3.  ``mpi_comm_size_(i32* comm, i32* [out] size, i32* [out] err)`` : 
    返回通信子(comm)中的进程数(size)
4.  ``mpi_comm_rank_(i32* comm, i32* [out] rank, i32* [out] err)`` : 
    返回当前进程在通信子中的进程号(rank)
5.  ``mpi_isend_(i32* buf, i32* count, i32* datatype, i32* dest, i32* tag, i32*
    comm, i32* [out] request, i32* [out] err)`` : 开始一个非阻塞的p2p地发送数据
    ,mpi_send是阻塞的. 这里buf的i32*类型实际上是不必要的. 实际上是LLVM通过函数
    调用的参数来反推出来的函数类型.
6.  ``mpi_irecv_(i32* buf, i32* count, i32* datatype, i32* source, i32* tag,
    i32* comm i32* [out] request, i32* [out] err)`` : 开始非阻塞的p2p接受数据,
    写入buf. 注意和recv不同的是,没有status参数. source可以为MPI_ANY_SOURCE(-1).
    tag可以为MPI_ANY_TAG(-1)
7.  ``mpi_allreduce_(i8* sendbuf, i8* [out] recvbuf, i32* count, i32* datatype,
    i32* op, i32* comm)`` : 将所有进程的值组合起来并将结果分发到所有进程.
8.  ``mpi_bcast_(i8* [in|out] buffer, i32* count, i32* datatype, i32* root,
    i32* comm, i32* err)`` *IR编译出来有两种格式!* , 将一个进程的数据扩散到其它
    所有进程.
9.  ``MPI_Scatter`` : 散射, 将每个进程需要的不同的数据分分别发出去. cgpop中没有
    使用该函数.
10. ``MPI_Gather`` : 聚集, 和散射相反, 将每个进程分散的数据收集起来. cgpop中没
    有使用该函数.
11. ``MPI_Allgather`` : 全局聚集, 将每个进程的数据搜集起来, 并广播到每个进程中去.
12. ``MPI_Type_create_struct`` : 创建一个新的派生数据类型, cgpop未使用.
13. ``MPI_Get_address`` : 获取内存单元地址, cgpop未使用.
14. ``MPI_Type_commit`` : 将派生数据类型注册到MPI系统中, 需要先用Bcast分发到所
    有进程.
15. ``MPI_Type_free`` : 将注册了的派生类型释放掉.
16. ``MPI_Wtime`` : 返回World时间, 即从过去某一时刻开始经过的秒数.
17. ``mpi_barrier_(i32* comm, i32* [out] err)`` : 阻塞所有进程直到它们都到达同一路障.
18. ``mpi_abort_(i32* comm, i32* [out] err)`` : 终止MPI执行环境并退出程序.
19. ``mpi_error_string_(i32* errno, i8* [out] buf, i32* [out] err_len, i32*
    [out] err, i32 buf_len)`` : 返回errno的字符串表达.
20. ``mpi_waitall_(i32* count, i8* request, i8* [out] status, i32* [out] err)``
    : 等待所有的request都完成了. 和isend,irecv是配套的.
21. ``mpi_win_create_(i8* base, i64* size, i32* disp_unit, i32* info, i32*
    comm, i32* win, i32* err)`` : 创建一个MPI Window对象. 是一个所有进程执行的
    集合调用, 用于RMA( *Remote Memory Access* )操作. 每个进程指定一块存在的内存
    空间暴露给RMA供该组的其它进程访问. Window包含窗口大小, 开始地址.
22. ``mpi_win_fence_(i32* assert, i32* win, i32* err)`` : 在一个MPI window上执
    行fence同步. *什么是fence同步?*
23. ``mpi_get_(i32* origin_addr, i32* origin_count, i32* origin_datatype, i32*
    target_rank, i64* target_disp, i32* target_count, i32* target_datatype,
    i32* win, i32* err)`` : 从一个远程进程的内存窗口获取数据. origin是本地的地
    址空间, target是远程的地址空间. 数据方向是从target到origin. disp是window开
    始到buffer的偏移量.
24. ``mpi_put_(i32* origin_addr, i32* origin_count, i32* origin_datatype, i32*
    target_rank, i64* target_disp, i32* target_count, i32* target_datatype,
    i32* win, i32* err)`` : 将数据推送到远程进程的内存窗口.数据方向是从origin到
    target.
25. ``mpi_comm_group_(i32* comm, i32* [out] group, i32* [out] err)`` : 访问给定
    通讯子所关联的组. (*什么是group?*)
26. ``mpi_group_incl_(i32* group, i32* n, i8* ranks, i32* newgroup, i32* err)``
    : 通过只在一个已经存在的组中抽取列出的成员并重新排序来创建新的组. (*incl是
    什么意思?*)
27. ``mpi_win_post_(i32* group, i32* assert, i32* win, i32* err)`` : 开始一个
    RMA暴露周期. (*需要详细信息*)
28. ``mpi_win_start_(i32* group, i32* assert, i32* win, i32* err)`` : 开始一个
    RMA访问周期. (*需要详细信息*)
29. ``mpi_win_complete_(i32* win, i32* err)`` : 结束一个RMA操作, 和
    mpi_win_start_对应. (*需要详细信息*)
30. ``mpi_win_wait_(i32* win, i32* err)`` : 结束一个RMA暴露周期, 和
    mpi_win_post_对应. (*需要详细信息*)

.. note:: 

    本章内容首先通过搜索文字版的英文DragonBook书,然后找到中文版的对应章节的具体位置
    ,来达到准确可靠的信息源的保障.

    另外更好的方法使用书后的索引表.

Q: 什么是必经节点 *Dominator* ?
---------------------------------

   A: 如果从entry到B的每一条路径都包含A,则流图中的节点A是节点B的必经节点. [#]_
   由必经节点构成的树称为 *必经节点树* (*DominatorTree*). 从节点i到节点exit的每
   一条可能的执行路径都包含节点p, 称节点p是i的 *后必经节点* [#]_
   (*postdominator*)

   .. [#] 高级编译器设计与实现 P124, 龙书中称为支配节点 P419
   .. [#] 高级编译器设计与实现 P132

Q: 什么是区间分析 *Interval Analysis* ?
-----------------------------------------

   A: 将流图划分为各种类型的区域,使得每个区域蜕化成一个新的节点, 常称为 *抽象节
   点* (*abstract node*), 并用进入或离开对应抽象节点的边替换进入或离开区域的边

   .. [#] 高级编译器设计与实现 P125 P144

Q: 什么是过程间优化 *interprocedural optimize*?
-------------------------------------------------

   A: 利用过程集合之间的调用关系, 对其中的一至多个过程,或按照他们的相互之间的关
   系来驱动优化的一些优化. [#]_

   .. [#] 高级编译器设计与实现 P437

Q: 什么是 *DataLayout* ?
---------------------------

   A: 定义和数据类型大小,偏移量,对齐相关的layout属性信息. 

Q: 什么是关键边 *Critical Edge* ?
-------------------------------------

    A: 我们把所有从一个具有多个后继的节点到达另一个具有多个前趋节点的边定义为
    流图的关键边. 通过在关键边上引入新的基本块,我们总是可以找到一个基本块作为放
    置表达式的适当位置. [#]_ 

   .. [#] DragonBook第9章5.2小节 P410

Q: 什么是循环不变量 *LoopInvariant* ?
---------------------------------------

    A:查看一个变量是否是循环不变量，循环不变量的概念似乎和我们学的概念有些不同,
    这里仅仅指的一个变量，在Loop里面是不变的。所以可以把它的计算移到循环之外,从
    而减少计算量。
    
    LLVM实现：如果Value不是指令（其它可能有常量等），则它是不变的。如果它是一个
    指令，但是定义不在循环之内，则也是不变的。

Q: 什么是循环不变量的提升?
----------------------------

    A: 如果参数是一个指令，并且是可提升的，于是提升它到指定的插入点或者是
    PreHeader，然后返回提升后的结果是不是循环不变的。该函数可以被认为是强化版的
    isLoopInvariant。

    提升是循环优化的方法，称为 loop-invariant-code-motion [#]_

    LLVM实现：如果该指令已经是不变的了，跳过，排除一些特殊的指令，跳过，首先提
    升指令的操作数，如果提升后不是不变的，则失败。否则继续提升本指令，并返回提
    升后的结果是否是不变的。

    提升仅仅是简单的移动指令即可。

.. [#] 高级编译器设计与实现 13章2节 P284

Q: 什么是循环的回边 *latch* ?
-------------------------------

    A: 回边是一个指向 *header* 的 BasicBlock，虽然形式定义是 *边* 但是在LLVM中
    是一个 BB

Q: 什么是Loop的 *trip count* ?
--------------------------------

   A: 循环的次数

Q: 什么是 *LoopPreheader* 和 *LoopPredecessor* ?
---------------------------------------------------
    
    A: 两者都是指向header的前趋，不同的是 Predecessor> Preheader, 其中
    Predecessor [url__]  是指的只有一个前趋指向Header，但是这个前趋有可能还指向
    了其它节点。即是一对多的关系，但是PreHeader [url__] 要求这个前趋有且只有指
    向Header，即是一对一的关系。

    需要注意的是两者在优化中是不对等的。明显的，looppredecessor可能会跳过循环，而preheader是安全的。

    __ http://llvm.org/docs/doxygen/html/classllvm_1_1LoopBase.html#a02a06d6c159b20080dda392b96c98b40
    __ http://llvm.org/docs/doxygen/html/classllvm_1_1LoopBase.html#a1bc74c76b876ad387293ecde0f21ed45

Q: 什么是 *LoopSimplifyForm* ?
--------------------------------

    A: 有一个 `preheader` , 一个 `latch` 和所有的 `exit` 退出节点(循环外)的前趋也都在循环内部。



.. note::

    下面的定义是开发程序中使用到的定义，非常的不准确，不稳定，将可能变动

Q: 什么是真退出( `True Exit` alias `For Loop Exit` )
------------------------------------------------------

    A: 对于有多个退出的循环而言，有一个退出是主要的退出，就像是For循环结束时候
    的自然退出，而其它退出可能是由于 break 造成的，也可能是如 ``if(quit) quit``
    这样的代码，它们都没有直接或间接的使用归纳变量(i)，并且循环退出时执行次数小
    于真退出时执行的次数。

    为了简化编程，定义当退出只有一个的时候,这个退出自动成为真退出,否则循环回边(
    `latch` )的出发点的退出是真退出。当然这个定义非常的不准确，以至于完全不能表
    达真退出的实际含义，所以将来有很大的几率变动。
